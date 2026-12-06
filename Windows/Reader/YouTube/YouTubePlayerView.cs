using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Reader.Engine;

namespace Reader;

public static class PlayerGlyphs
{
    public static UIElement Seek(bool forward, double size, int seconds = 10)
    {
        var grid = new Grid { Width = size * 1.3, Height = size * 1.3 };
        grid.Children.Add(new FontIcon
        {
            Glyph = "",
            FontSize = size,
            RenderTransformOrigin = new Windows.Foundation.Point(0.5, 0.5),
            RenderTransform = new ScaleTransform { ScaleX = forward ? 1 : -1 },
        });
        grid.Children.Add(new TextBlock
        {
            Text = seconds.ToString(),
            FontSize = size * 0.36,
            FontWeight = FontWeights.SemiBold,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
        });
        return grid;
    }
}

public sealed class YouTubePlayerView : Grid
{
    const double ContentPadding = 24;

    public event Action<string>? OpenLink;
    public event Action? FullScreenRequested;

    readonly ContentItem article;
    readonly EngineClient engine;
    readonly YouTubeSession session = YouTubeSession.Shared;
    readonly PictureInPicture pictureInPicture = PictureInPicture.Shared;
    readonly ScrollViewer scroll;
    readonly Border videoFrame;
    readonly Grid videoHost = new();
    readonly Grid pipOverlay;
    readonly Grid adOverlay;
    readonly Button skipAdButton;
    readonly FontIcon playGlyph = new() { Glyph = "", FontSize = 16 };
    readonly FontIcon pipGlyph = new() { Glyph = "", FontSize = 16 };
    readonly Slider scrubber;
    readonly TextBlock elapsedText = new() { Style = Caption(), VerticalAlignment = VerticalAlignment.Center };
    readonly TextBlock durationText = new() { Style = Caption(), VerticalAlignment = VerticalAlignment.Center };
    readonly Button chaptersButton;
    readonly TextBlock descriptionText;
    readonly Border descriptionDivider;
    readonly List<Button> transportButtons = [];
    bool isScrubbing;
    bool isUpdatingScrubber;
    DispatcherTimerLite? pendingTap;

    public YouTubePlayerView(ContentItem article, EngineClient engine)
    {
        this.article = article;
        this.engine = engine;

        videoFrame = new Border
        {
            CornerRadius = new CornerRadius(12),
            Background = new SolidColorBrush(Colors.Black),
            HorizontalAlignment = HorizontalAlignment.Center,
        };
        var videoArea = new Grid();
        videoArea.Children.Add(videoHost);
        // Takes the mouse instead of the page, so YouTube's player can't hide the pointer or react on its own.
        var hitLayer = new Border { Background = new SolidColorBrush(Colors.Transparent) };
        hitLayer.Tapped += (_, _) => ScheduleTap();
        hitLayer.DoubleTapped += (_, _) =>
        {
            pendingTap?.Cancel();
            pendingTap = null;
            EnterFullScreen();
        };
        videoArea.Children.Add(hitLayer);
        (pipOverlay, adOverlay, skipAdButton) = Overlays();
        videoArea.Children.Add(adOverlay);
        videoArea.Children.Add(pipOverlay);
        videoFrame.Child = videoArea;

        scrubber = new Slider
        {
            Minimum = 0,
            Maximum = 1,
            StepFrequency = 0.1,
            IsThumbToolTipEnabled = false,
            VerticalAlignment = VerticalAlignment.Center,
            IsEnabled = false,
        };
        scrubber.AddHandler(PointerPressedEvent, new PointerEventHandler((_, _) => isScrubbing = true), true);
        scrubber.AddHandler(PointerReleasedEvent, new PointerEventHandler((_, _) =>
        {
            isScrubbing = false;
            session.Seek(scrubber.Value);
        }), true);
        scrubber.AddHandler(PointerCaptureLostEvent, new PointerEventHandler((_, _) => isScrubbing = false), true);
        scrubber.ValueChanged += (_, e) =>
        {
            if (isUpdatingScrubber) return;
            elapsedText.Text = YouTubeSession.FormatTime(e.NewValue);
            if (!isScrubbing) session.Seek(e.NewValue);
        };
        chaptersButton = IconButton(new FontIcon { Glyph = "", FontSize = 16 }, null);
        ToolTipService.SetToolTip(chaptersButton, Loc.T("Integrations", "YouTube.Chapters"));
        chaptersButton.Visibility = Visibility.Collapsed;

        var controls = new Grid { ColumnSpacing = 6 };
        void Column(UIElement element, GridLength width)
        {
            controls.ColumnDefinitions.Add(new ColumnDefinition { Width = width });
            SetColumn((FrameworkElement)element, controls.ColumnDefinitions.Count - 1);
            controls.Children.Add(element);
        }
        Column(Transport(IconButton(PlayerGlyphs.Seek(forward: false, 16), () => SeekBy(-10))), GridLength.Auto);
        Column(Transport(IconButton(playGlyph, session.TogglePlayPause)), GridLength.Auto);
        Column(Transport(IconButton(PlayerGlyphs.Seek(forward: true, 16), () => SeekBy(10))), GridLength.Auto);
        Column(elapsedText, GridLength.Auto);
        Column(scrubber, new GridLength(1, GridUnitType.Star));
        Column(durationText, GridLength.Auto);
        Column(chaptersButton, GridLength.Auto);
        Column(Transport(IconButton(pipGlyph, () => pictureInPicture.Toggle(session))), GridLength.Auto);
        Column(Transport(IconButton(new FontIcon { Glyph = "", FontSize = 16 }, EnterFullScreen)), GridLength.Auto);
        var browser = IconButton(new FontIcon { Glyph = "", FontSize = 16 }, () => OpenLink?.Invoke(article.Url));
        ToolTipService.SetToolTip(browser, Loc.T("Integrations", "YouTube.OpenInBrowser"));
        Column(browser, GridLength.Auto);

        var details = new StackPanel { Spacing = 8 };
        details.Children.Add(new TextBlock
        {
            Text = article.Title,
            FontSize = 22,
            FontWeight = FontWeights.Bold,
            TextWrapping = TextWrapping.Wrap,
            IsTextSelectionEnabled = true,
        });
        var meta = string.Join(" · ", new[] { article.FeedTitle, article.Published is { } date ? Dates.Long(date) : null }.Where(part => !string.IsNullOrEmpty(part)));
        details.Children.Add(new TextBlock { Text = meta, Foreground = Resource("TextFillColorSecondaryBrush") });
        descriptionDivider = new Border { Height = 1, Background = Resource("DividerStrokeColorDefaultBrush"), Visibility = Visibility.Collapsed, Margin = new Thickness(0, 4, 0, 4) };
        details.Children.Add(descriptionDivider);
        descriptionText = new TextBlock { TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true, Visibility = Visibility.Collapsed };
        details.Children.Add(descriptionText);

        var stack = new StackPanel { Spacing = 16, Padding = new Thickness(ContentPadding), MaxWidth = 1100 };
        stack.Children.Add(videoFrame);
        stack.Children.Add(controls);
        stack.Children.Add(details);
        scroll = new ScrollViewer { Content = stack, HorizontalScrollMode = ScrollMode.Disabled, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
        scroll.SizeChanged += (_, _) => LayOutVideo();
        Children.Add(scroll);

        Loaded += OnLoaded;
        Unloaded += OnUnloaded;
    }

    static Style Caption() => (Style)Application.Current.Resources["CaptionTextBlockStyle"];

    static Brush Resource(string key) => (Brush)Application.Current.Resources[key];

    Button Transport(Button button)
    {
        transportButtons.Add(button);
        button.IsEnabled = false;
        return button;
    }

    static Button IconButton(UIElement content, Action? action)
    {
        var button = new Button
        {
            Content = content,
            Width = 36,
            Height = 32,
            Padding = new Thickness(0),
            Background = new SolidColorBrush(Colors.Transparent),
            BorderThickness = new Thickness(0),
        };
        if (action != null) button.Click += (_, _) => action();
        return button;
    }

    (Grid, Grid, Button) Overlays()
    {
        var pip = new Grid { Background = new SolidColorBrush(Colors.Black), Visibility = Visibility.Collapsed };
        var label = new StackPanel { Spacing = 8, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, RequestedTheme = ElementTheme.Dark };
        label.Children.Add(new FontIcon { Glyph = "", FontSize = 34, Foreground = Resource("TextFillColorSecondaryBrush") });
        label.Children.Add(new TextBlock { Text = Loc.T("Integrations", "YouTube.PiP.Active"), Foreground = Resource("TextFillColorSecondaryBrush"), HorizontalAlignment = HorizontalAlignment.Center });
        pip.Children.Add(label);
        pip.Tapped += (_, e) =>
        {
            e.Handled = true;
            pictureInPicture.Exit(session, returningToContent: true);
        };

        var ad = new Grid { Padding = new Thickness(10), VerticalAlignment = VerticalAlignment.Bottom, Visibility = Visibility.Collapsed, RequestedTheme = ElementTheme.Dark };
        ad.Children.Add(new Border
        {
            Background = new SolidColorBrush(Windows.UI.Color.FromArgb(150, 30, 30, 30)),
            CornerRadius = new CornerRadius(12),
            Padding = new Thickness(10, 4, 10, 4),
            HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Center,
            Child = new TextBlock { Text = Loc.T("Integrations", "YouTube.Ad.Label"), Style = Caption(), FontWeight = FontWeights.Bold, Foreground = new SolidColorBrush(Colors.White) },
        });
        var skip = new Button
        {
            Content = Loc.T("Integrations", "YouTube.Ad.Skip"),
            Style = (Style)Application.Current.Resources["AccentButtonStyle"],
            HorizontalAlignment = HorizontalAlignment.Right,
            Visibility = Visibility.Collapsed,
        };
        skip.Click += (_, _) => session.SkipAd();
        ad.Children.Add(skip);
        return (pip, ad, skip);
    }

    void OnLoaded(object sender, RoutedEventArgs e)
    {
        session.Changed += Update;
        session.TimeChanged += UpdateTime;
        pictureInPicture.Changed += Update;
        var webView = session.Holds(article) ? pictureInPicture.Reclaim(session) : null;
        webView ??= session.Adopt(article, engine);
        if (webView.Parent is Panel parent && parent != videoHost) parent.Children.Remove(webView);
        if (webView.Parent == null)
        {
            YouTubeSession.PrepareToMove(webView);
            videoHost.Children.Insert(0, webView);
        }
        Update();
        UpdateTime();
    }

    void OnUnloaded(object sender, RoutedEventArgs e)
    {
        session.Changed -= Update;
        session.TimeChanged -= UpdateTime;
        pictureInPicture.Changed -= Update;
        // A video playing in Picture in Picture keeps going after the reader moves on.
        if (session.Holds(article) && !pictureInPicture.IsActive) session.Stop();
    }

    void Update()
    {
        if (!session.Holds(article)) return;
        var isPiP = session.IsPagePiP || pictureInPicture.IsActive;
        pipOverlay.Visibility = isPiP ? Visibility.Visible : Visibility.Collapsed;
        adOverlay.Visibility = !isPiP && session.IsAd ? Visibility.Visible : Visibility.Collapsed;
        skipAdButton.Visibility = session.IsAdSkippable ? Visibility.Visible : Visibility.Collapsed;
        playGlyph.Glyph = session.IsPlaying ? "" : "";
        pipGlyph.Glyph = pictureInPicture.IsActive ? "" : "";
        foreach (var button in transportButtons) button.IsEnabled = session.WebView != null;
        scrubber.IsEnabled = session.Duration > 0;
        if (session.Chapters.Count > 0 && chaptersButton.Flyout == null)
        {
            var menu = new MenuFlyout();
            foreach (var chapter in session.Chapters)
            {
                var item = new MenuFlyoutItem { Text = $"{chapter.Timestamp}  {chapter.Title}" };
                item.Click += (_, _) => session.Seek(chapter.StartTime);
                menu.Items.Add(item);
            }
            chaptersButton.Flyout = menu;
            chaptersButton.Visibility = Visibility.Visible;
        }
        if (session.Description is { Length: > 0 } description && descriptionText.Text != description)
        {
            descriptionText.Text = description;
            descriptionText.Visibility = descriptionDivider.Visibility = Visibility.Visible;
        }
        LayOutVideo();
    }

    void UpdateTime()
    {
        if (!session.Holds(article)) return;
        durationText.Text = YouTubeSession.FormatTime(session.Duration);
        if (isScrubbing) return;
        isUpdatingScrubber = true;
        scrubber.Maximum = Math.Max(session.Duration, 1);
        scrubber.Value = Math.Min(session.CurrentTime, scrubber.Maximum);
        scrubber.IsEnabled = session.Duration > 0;
        isUpdatingScrubber = false;
        elapsedText.Text = YouTubeSession.FormatTime(session.CurrentTime);
    }

    void LayOutVideo()
    {
        var ratio = session.Holds(article) ? session.AspectRatio : 16.0 / 9;
        var width = Math.Min(scroll.ActualWidth, 1100) - ContentPadding * 2;
        var maximumHeight = scroll.ActualHeight - ContentPadding * 2;
        if (maximumHeight > 0) width = Math.Min(width, maximumHeight * ratio);
        if (width <= 0) return;
        videoFrame.Width = width;
        videoFrame.Height = width / ratio;
    }

    void SeekBy(double offset) => session.SeekBy(offset);

    void ScheduleTap()
    {
        pendingTap?.Cancel();
        pendingTap = new DispatcherTimerLite(DispatcherQueue, TimeSpan.FromMilliseconds(250), () =>
        {
            pendingTap = null;
            session.TogglePlayPause();
        });
    }

    void EnterFullScreen()
    {
        pictureInPicture.Exit(session, returningToContent: true);
        FullScreenRequested?.Invoke();
    }

    public void ReturnFromFullScreen(WebView2 webView)
    {
        if (webView.Parent != null || !IsLoaded) return;
        YouTubeSession.PrepareToMove(webView);
        videoHost.Children.Insert(0, webView);
    }
}

sealed class DispatcherTimerLite
{
    readonly Microsoft.UI.Dispatching.DispatcherQueueTimer timer;

    public DispatcherTimerLite(Microsoft.UI.Dispatching.DispatcherQueue queue, TimeSpan delay, Action action)
    {
        timer = queue.CreateTimer();
        timer.Interval = delay;
        timer.IsRepeating = false;
        timer.Tick += (_, _) => action();
        timer.Start();
    }

    public void Cancel() => timer.Stop();
}
