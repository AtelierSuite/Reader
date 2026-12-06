using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;

namespace Reader;

sealed partial class PictureInPictureWindow : Window
{
    const double ScreenMargin = 16;
    const double LongestSide = 400;
    const double ShortestSide = 135;
    const double ThrowProjection = 0.2;
    const double MaximumThrowSpeed = 6000;
    const double DragThreshold = 3;

    readonly YouTubeSession session;
    readonly PictureInPicture owner;
    readonly IntPtr hwnd;
    readonly Grid host = new();
    readonly Grid controls;
    readonly FontIcon playGlyph = new() { Glyph = "", FontSize = 30 };
    readonly SubclassProc subclass;
    readonly Stopwatch clock = Stopwatch.StartNew();
    readonly List<(POINT Location, double Time)> dragSamples = [];
    readonly DispatcherQueueTimer animationTimer;
    readonly DispatcherQueueTimer dragTimer;
    double ratio = 16.0 / 9;
    bool hasShown;
    bool isPresented;
    bool isShuttingDown;
    bool isPointerDown;
    bool isDragging;
    POINT dragStartCursor;
    PointInt32 dragStartOrigin;
    (PointInt32 From, PointInt32 To, double Start)? animation;

    public PictureInPictureWindow(YouTubeSession session, PictureInPicture owner)
    {
        this.session = session;
        this.owner = owner;
        hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        Title = "Reader";

        var root = new Grid { Background = new SolidColorBrush(Colors.Black), RequestedTheme = ElementTheme.Dark };
        root.Children.Add(host);
        var dragLayer = new Border { Background = new SolidColorBrush(Colors.Transparent) };
        dragLayer.PointerPressed += OnPointerPressed;
        dragLayer.PointerMoved += OnPointerMoved;
        dragLayer.PointerReleased += OnPointerReleased;
        dragLayer.PointerCaptureLost += (_, _) => FinishDrag();
        root.Children.Add(dragLayer);
        controls = Controls();
        root.Children.Add(controls);
        root.PointerEntered += (_, _) => SetControlsVisible(true);
        root.PointerExited += (_, _) => SetControlsVisible(false);
        Content = root;

        var presenter = OverlappedPresenter.Create();
        presenter.IsAlwaysOnTop = true;
        presenter.IsMaximizable = false;
        presenter.IsMinimizable = false;
        presenter.IsResizable = true;
        presenter.SetBorderAndTitleBar(true, false);
        AppWindow.SetPresenter(presenter);
        AppWindow.IsShownInSwitchers = false;
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "Reader.ico"));
        AppWindow.Closing += (_, e) =>
        {
            if (isShuttingDown) return;
            e.Cancel = true;
            session.Pause();
            owner.Exit(session, returningToContent: false);
        };

        subclass = WindowProc;
        SetWindowSubclass(hwnd, subclass, (UIntPtr)1, UIntPtr.Zero);
        animationTimer = DispatcherQueue.CreateTimer();
        animationTimer.Interval = TimeSpan.FromMilliseconds(8);
        animationTimer.Tick += (_, _) => StepAnimation();
        dragTimer = DispatcherQueue.CreateTimer();
        dragTimer.Interval = TimeSpan.FromMilliseconds(8);
        dragTimer.Tick += (_, _) => FollowCursor();
        session.Changed += () => playGlyph.Glyph = session.IsPlaying ? "" : "";
    }

    // MARK: - Controls

    Grid Controls()
    {
        var layer = new Grid { Opacity = 0, IsHitTestVisible = false, OpacityTransition = new ScalarTransition { Duration = TimeSpan.FromMilliseconds(200) } };
        layer.Children.Add(new Border { Background = new SolidColorBrush(Windows.UI.Color.FromArgb(51, 0, 0, 0)), IsHitTestVisible = false });
        var close = GlassButton(new FontIcon { Glyph = "", FontSize = 15 }, 40, () =>
        {
            session.Pause();
            owner.Exit(session, returningToContent: false);
        });
        close.HorizontalAlignment = HorizontalAlignment.Left;
        close.VerticalAlignment = VerticalAlignment.Top;
        close.Margin = new Thickness(12);
        layer.Children.Add(close);
        var show = GlassButton(new FontIcon { Glyph = "", FontSize = 15 }, 40, () => owner.Exit(session, returningToContent: true));
        show.HorizontalAlignment = HorizontalAlignment.Right;
        show.VerticalAlignment = VerticalAlignment.Top;
        show.Margin = new Thickness(12);
        ToolTipService.SetToolTip(show, Loc.T("Mac", "Player.ShowVideo"));
        layer.Children.Add(show);
        var transport = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 18, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        transport.Children.Add(GlassButton(PlayerGlyphs.Seek(forward: false, 20), 48, () => session.SeekBy(-10)));
        transport.Children.Add(GlassButton(playGlyph, 64, session.TogglePlayPause));
        transport.Children.Add(GlassButton(PlayerGlyphs.Seek(forward: true, 20), 48, () => session.SeekBy(10)));
        layer.Children.Add(transport);
        return layer;
    }

    static Button GlassButton(UIElement content, double diameter, Action action)
    {
        var button = new Button
        {
            Content = content,
            Width = diameter,
            Height = diameter,
            Padding = new Thickness(0),
            CornerRadius = new CornerRadius(diameter / 2),
            Background = new SolidColorBrush(Windows.UI.Color.FromArgb(64, 255, 255, 255)),
            Foreground = new SolidColorBrush(Colors.White),
            BorderBrush = new SolidColorBrush(Windows.UI.Color.FromArgb(48, 255, 255, 255)),
            BorderThickness = new Thickness(1),
        };
        button.Click += (_, _) => action();
        return button;
    }

    void SetControlsVisible(bool visible)
    {
        if (visible && isDragging) return;
        controls.Opacity = visible ? 1 : 0;
        controls.IsHitTestVisible = visible;
    }

    // MARK: - Web view

    public void Hold(WebView2 webView)
    {
        host.Children.Clear();
        YouTubeSession.PrepareToMove(webView);
        host.Children.Add(webView);
    }

    public WebView2? Release()
    {
        var webView = host.Children.OfType<WebView2>().FirstOrDefault();
        if (webView != null) host.Children.Remove(webView);
        return webView;
    }

    // MARK: - Presenting

    double Scale => GetDpiForWindow(hwnd) / 96.0;

    public void Present(double aspectRatio)
    {
        ratio = Math.Max(aspectRatio, 0.3);
        var wasVisible = isPresented;
        isPresented = true;
        if (hasShown) SetCloaked(false);
        else
        {
            hasShown = true;
            Activate();
        }
        // Sized once shown: before that, the frame still counts the title bar the presenter removes.
        var scale = Scale;
        var (width, height) = ratio >= 1 ? (LongestSide, LongestSide / ratio) : (LongestSide * ratio, LongestSide);
        var (extraWidth, extraHeight) = FrameExtra();
        AppWindow.Resize(new SizeInt32((int)Math.Round(width * scale) + extraWidth, (int)Math.Round(height * scale) + extraHeight));
        if (!wasVisible)
        {
            var work = DisplayArea.GetFromWindowId(Win32Interop.GetWindowIdFromWindow(GetForegroundWindow()), DisplayAreaFallback.Primary).WorkArea;
            var bounds = VisibleBounds();
            var margin = (int)Math.Round(ScreenMargin * scale);
            MoveVisible(new PointInt32(work.X + work.Width - bounds.Width - margin, work.Y + work.Height - bounds.Height - margin));
        }
        SetControlsVisible(false);
        SnapToEdge(default, animated: false);
    }

    public void Shutdown()
    {
        isShuttingDown = true;
        Close();
    }

    public void Dismiss()
    {
        animationTimer.Stop();
        animation = null;
        isPresented = false;
        SetCloaked(true);
    }

    // Cloaked, not hidden: WebView2 keeps following the visibility of a window it has left.
    void SetCloaked(bool isCloaked)
    {
        var value = isCloaked ? 1 : 0;
        DwmSetWindowAttribute(hwnd, 13, ref value, sizeof(int));
        var presenter = (OverlappedPresenter)AppWindow.Presenter;
        presenter.IsAlwaysOnTop = !isCloaked;
    }

    // MARK: - Dragging

    void OnPointerPressed(object sender, PointerRoutedEventArgs e)
    {
        if (!e.GetCurrentPoint(null).Properties.IsLeftButtonPressed) return;
        ((UIElement)sender).CapturePointer(e.Pointer);
        animationTimer.Stop();
        animation = null;
        isPointerDown = true;
        isDragging = false;
        GetCursorPos(out dragStartCursor);
        dragStartOrigin = AppWindow.Position;
        dragSamples.Clear();
        dragSamples.Add((dragStartCursor, clock.Elapsed.TotalSeconds));
        e.Handled = true;
    }

    void OnPointerMoved(object sender, PointerRoutedEventArgs e)
    {
        if (!isPointerDown || isDragging || !HasPassedDragThreshold()) return;
        isDragging = true;
        SetControlsVisible(false);
        dragTimer.Start();
        FollowCursor();
    }

    bool HasPassedDragThreshold()
    {
        GetCursorPos(out var cursor);
        var (dx, dy) = (cursor.X - dragStartCursor.X, cursor.Y - dragStartCursor.Y);
        return Math.Sqrt(dx * dx + dy * dy) >= DragThreshold * Scale;
    }

    // Polled per frame: pointer events arrive in bursts while the window moves.
    void FollowCursor()
    {
        GetCursorPos(out var cursor);
        AppWindow.Move(new PointInt32(dragStartOrigin.X + cursor.X - dragStartCursor.X, dragStartOrigin.Y + cursor.Y - dragStartCursor.Y));
        var now = clock.Elapsed.TotalSeconds;
        dragSamples.Add((cursor, now));
        dragSamples.RemoveAll(sample => now - sample.Time > 0.1);
    }

    void OnPointerReleased(object sender, PointerRoutedEventArgs e)
    {
        // A quick flick can end before any move arrives.
        if (isPointerDown && !isDragging && HasPassedDragThreshold()) isDragging = true;
        var wasClick = isPointerDown && !isDragging;
        ((UIElement)sender).ReleasePointerCapture(e.Pointer);
        if (wasClick)
        {
            isPointerDown = false;
            session.TogglePlayPause();
        }
        else FinishDrag();
    }

    void FinishDrag()
    {
        isPointerDown = false;
        if (!isDragging) return;
        FollowCursor();
        dragTimer.Stop();
        isDragging = false;
        SnapToEdge(ThrowVelocity(), animated: true);
        dragSamples.Clear();
    }

    (double X, double Y) ThrowVelocity()
    {
        if (dragSamples.Count < 2) return default;
        var (first, last) = (dragSamples[0], dragSamples[^1]);
        var elapsed = last.Time - first.Time;
        if (elapsed <= 0.01) return default;
        var limit = MaximumThrowSpeed * Scale;
        double Clamped(double speed) => Math.Clamp(speed, -limit, limit);
        return (Clamped((last.Location.X - first.Location.X) / elapsed), Clamped((last.Location.Y - first.Location.Y) / elapsed));
    }

    // MARK: - Snapping

    void SnapToEdge((double X, double Y) throwVelocity, bool animated)
    {
        if (!isPresented) return;
        var frame = VisibleBounds();
        var landing = new PointInt32(
            (int)Math.Round(frame.X + frame.Width / 2.0 + throwVelocity.X * ThrowProjection),
            (int)Math.Round(frame.Y + frame.Height / 2.0 + throwVelocity.Y * ThrowProjection));
        var work = DisplayArea.GetFromPoint(landing, DisplayAreaFallback.Nearest).WorkArea;
        var margin = ScreenMargin * Scale;
        var (left, top) = (work.X + margin, work.Y + margin);
        var (right, bottom) = (work.X + work.Width - margin, work.Y + work.Height - margin);
        var cornerZone = (bottom - top) / 4;
        var x = landing.X < (left + right) / 2 ? left : right - frame.Width;
        double y;
        if (landing.Y < top + cornerZone) y = top;
        else if (landing.Y > bottom - cornerZone) y = bottom - frame.Height;
        else y = Math.Clamp(landing.Y - frame.Height / 2.0, top, Math.Max(top, bottom - frame.Height));
        var target = new PointInt32((int)Math.Round(x), (int)Math.Round(y));
        if (target.X == frame.X && target.Y == frame.Y) return;
        if (!animated)
        {
            MoveVisible(target);
            return;
        }
        animation = (new PointInt32(frame.X, frame.Y), target, clock.Elapsed.TotalSeconds);
        animationTimer.Start();
    }

    void StepAnimation()
    {
        if (animation is not { } current)
        {
            animationTimer.Stop();
            return;
        }
        var progress = Math.Min((clock.Elapsed.TotalSeconds - current.Start) / 0.35, 1);
        var eased = Easing(progress);
        MoveVisible(new PointInt32(
            (int)Math.Round(current.From.X + (current.To.X - current.From.X) * eased),
            (int)Math.Round(current.From.Y + (current.To.Y - current.From.Y) * eased)));
        if (progress >= 1)
        {
            animation = null;
            animationTimer.Stop();
        }
    }

    // The Mac panel's cubic-bezier(0.2, 0.9, 0.25, 1).
    static double Easing(double t)
    {
        const double x1 = 0.2, y1 = 0.9, x2 = 0.25, y2 = 1;
        static double Bezier(double s, double a, double b) => 3 * (1 - s) * (1 - s) * s * a + 3 * (1 - s) * s * s * b + s * s * s;
        double low = 0, high = 1, parameter = t;
        for (var i = 0; i < 24; i++)
        {
            parameter = (low + high) / 2;
            if (Bezier(parameter, x1, x2) < t) low = parameter; else high = parameter;
        }
        return Bezier(parameter, y1, y2);
    }

    // Without the invisible resize borders.
    RectInt32 VisibleBounds()
    {
        GetWindowRect(hwnd, out var window);
        if (DwmGetWindowAttribute(hwnd, 9, out var frame, Marshal.SizeOf<RECT>()) != 0) frame = window;
        return new RectInt32(frame.Left, frame.Top, frame.Right - frame.Left, frame.Bottom - frame.Top);
    }

    void MoveVisible(PointInt32 origin)
    {
        GetWindowRect(hwnd, out var window);
        var visible = VisibleBounds();
        AppWindow.Move(new PointInt32(origin.X - (visible.X - window.Left), origin.Y - (visible.Y - window.Top)));
    }

    // MARK: - Window messages

    const uint WM_GETMINMAXINFO = 0x0024, WM_SIZING = 0x0214, WM_EXITSIZEMOVE = 0x0232, WM_DISPLAYCHANGE = 0x007E, WM_SETTINGCHANGE = 0x001A;

    IntPtr WindowProc(IntPtr window, uint message, IntPtr wParam, IntPtr lParam, UIntPtr id, UIntPtr data)
    {
        switch (message)
        {
            case WM_SIZING:
                KeepAspectRatio((int)wParam, lParam);
                return 1;
            case WM_GETMINMAXINFO:
            {
                var (extraWidth, extraHeight) = FrameExtra();
                var scale = Scale;
                var (width, height) = ratio >= 1 ? (ShortestSide * ratio, ShortestSide) : (ShortestSide, ShortestSide / ratio);
                Marshal.WriteInt32(lParam, 24, (int)Math.Round(width * scale) + extraWidth);
                Marshal.WriteInt32(lParam, 28, (int)Math.Round(height * scale) + extraHeight);
                return 0;
            }
            case WM_EXITSIZEMOVE:
                SnapToEdge(default, animated: true);
                break;
            case WM_DISPLAYCHANGE or WM_SETTINGCHANGE:
                DispatcherQueue.TryEnqueue(() => SnapToEdge(default, animated: false));
                break;
        }
        return DefSubclassProc(window, message, wParam, lParam);
    }

    (int Width, int Height) FrameExtra()
    {
        GetWindowRect(hwnd, out var window);
        GetClientRect(hwnd, out var client);
        return (window.Right - window.Left - client.Right, window.Bottom - window.Top - client.Bottom);
    }

    void KeepAspectRatio(int edge, IntPtr rectPointer)
    {
        var rect = Marshal.PtrToStructure<RECT>(rectPointer);
        var (extraWidth, extraHeight) = FrameExtra();
        var clientWidth = rect.Right - rect.Left - extraWidth;
        var clientHeight = rect.Bottom - rect.Top - extraHeight;
        switch (edge)
        {
            case 3 or 6:
                rect.Right = rect.Left + (int)Math.Round(clientHeight * ratio) + extraWidth;
                break;
            case 4 or 5:
                rect.Top = rect.Bottom - (int)Math.Round(clientWidth / ratio) - extraHeight;
                break;
            default:
                rect.Bottom = rect.Top + (int)Math.Round(clientWidth / ratio) + extraHeight;
                break;
        }
        Marshal.StructureToPtr(rect, rectPointer, false);
    }

    [StructLayout(LayoutKind.Sequential)]
    struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    struct POINT { public int X, Y; }

    delegate IntPtr SubclassProc(IntPtr window, uint message, IntPtr wParam, IntPtr lParam, UIntPtr id, UIntPtr data);

    [DllImport("comctl32.dll")]
    static extern bool SetWindowSubclass(IntPtr window, SubclassProc proc, UIntPtr id, UIntPtr data);

    [DllImport("comctl32.dll")]
    static extern IntPtr DefSubclassProc(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    static extern bool GetWindowRect(IntPtr window, out RECT rect);

    [DllImport("user32.dll")]
    static extern bool GetClientRect(IntPtr window, out RECT rect);

    [DllImport("user32.dll")]
    static extern bool GetCursorPos(out POINT point);

    [DllImport("user32.dll")]
    static extern uint GetDpiForWindow(IntPtr window);

    [DllImport("user32.dll")]
    static extern IntPtr GetForegroundWindow();

    [DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

    [DllImport("dwmapi.dll")]
    static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out RECT value, int size);
}
