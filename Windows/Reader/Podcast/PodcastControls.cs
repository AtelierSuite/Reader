using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;

namespace Reader;

/// The shared player's position, read twice a second while playing, with the elapsed and remaining time below.
public sealed class PodcastScrubber : StackPanel
{
    readonly PodcastPlayer player = PodcastPlayer.Shared;
    readonly Slider slider;
    readonly TextBlock elapsed = Label();
    readonly TextBlock remaining = Label();
    readonly DispatcherQueueTimer timer;
    bool isScrubbing;
    bool isUpdating;

    public PodcastScrubber()
    {
        Spacing = 0;
        slider = new Slider { Minimum = 0, Maximum = 1, StepFrequency = 0.1, IsThumbToolTipEnabled = false };
        slider.AddHandler(PointerPressedEvent, new PointerEventHandler((_, _) => isScrubbing = true), true);
        slider.AddHandler(PointerReleasedEvent, new PointerEventHandler((_, _) =>
        {
            isScrubbing = false;
            player.Seek(slider.Value);
        }), true);
        slider.AddHandler(PointerCaptureLostEvent, new PointerEventHandler((_, _) => isScrubbing = false), true);
        slider.ValueChanged += (_, e) =>
        {
            if (isUpdating) return;
            ShowTime(e.NewValue);
            if (!isScrubbing) player.Seek(e.NewValue);
        };
        Children.Add(slider);
        var labels = new Grid { Margin = new Thickness(0, -6, 0, 0) };
        remaining.HorizontalAlignment = HorizontalAlignment.Right;
        labels.Children.Add(elapsed);
        labels.Children.Add(remaining);
        Children.Add(labels);

        timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(500);
        timer.Tick += (_, _) => Update();
        Loaded += (_, _) =>
        {
            player.Changed += Update;
            player.Seeked += Update;
            Update();
        };
        Unloaded += (_, _) =>
        {
            player.Changed -= Update;
            player.Seeked -= Update;
            timer.Stop();
        };
    }

    static TextBlock Label() => new()
    {
        Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
        Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
    };

    void Update()
    {
        if (player.IsPlaying) timer.Start();
        else timer.Stop();
        if (isScrubbing) return;
        isUpdating = true;
        slider.Maximum = Math.Max(player.Duration, 1);
        slider.Value = Math.Min(player.CurrentTime, slider.Maximum);
        slider.IsEnabled = player.Duration > 0;
        isUpdating = false;
        ShowTime(player.CurrentTime);
    }

    void ShowTime(double time)
    {
        elapsed.Text = YouTubeSession.FormatTime(time);
        remaining.Text = "-" + YouTubeSession.FormatTime(Math.Max(player.Duration - time, 0));
    }
}

/// Back 15, play or pause and forward 30, with the speed menu on the right, as on the Mac.
public sealed class PodcastPlaybackControls : StackPanel
{
    const double SpeedMenuWidth = 52;

    readonly PodcastPlayer player = PodcastPlayer.Shared;
    readonly Func<bool> isCurrentEpisode;
    readonly Button back;
    readonly Button forward;
    readonly FontIcon playGlyph = new() { FontSize = 22 };
    readonly DropDownButton speed;

    public PodcastPlaybackControls(Func<bool> isCurrentEpisode, Action onPlay, double playSize = 52)
    {
        this.isCurrentEpisode = isCurrentEpisode;
        Orientation = Orientation.Horizontal;
        Spacing = 24;
        // Balances the speed menu, so play and pause sit in the middle.
        Children.Add(new Border { Width = SpeedMenuWidth });
        back = Plain(PlayerGlyphs.Seek(forward: false, 20, seconds: 15), player.SkipBackward);
        Children.Add(back);
        var playFace = new Grid { Width = playSize, Height = playSize };
        playFace.Children.Add(new Ellipse { Fill = Resource("TextFillColorPrimaryBrush"), Opacity = 0.14 });
        playFace.Children.Add(playGlyph);
        playGlyph.FontSize = playSize * 0.42;
        Children.Add(Plain(playFace, () =>
        {
            if (isCurrentEpisode()) player.TogglePlayPause();
            else onPlay();
        }));
        forward = Plain(PlayerGlyphs.Seek(forward: true, 20, seconds: 30), player.SkipForward);
        Children.Add(forward);
        speed = new DropDownButton
        {
            Width = SpeedMenuWidth,
            Padding = new Thickness(6, 4, 4, 4),
            Background = new SolidColorBrush(Colors.Transparent),
            BorderThickness = new Thickness(0),
            VerticalAlignment = VerticalAlignment.Center,
        };
        ToolTipService.SetToolTip(speed, Loc.T("Podcast", "PlaybackSpeed"));
        var menu = new MenuFlyout();
        foreach (var preset in PodcastPlayer.SpeedPresets)
        {
            var item = new RadioMenuFlyoutItem { Text = PodcastPlayer.SpeedLabel(preset), GroupName = "PodcastSpeed" };
            item.Click += (_, _) => player.SetRate(preset);
            menu.Items.Add(item);
        }
        menu.Opening += (_, _) =>
        {
            foreach (var item in menu.Items.OfType<RadioMenuFlyoutItem>()) item.IsChecked = item.Text == PodcastPlayer.SpeedLabel(player.Rate);
        };
        speed.Flyout = menu;
        Children.Add(speed);

        Loaded += (_, _) =>
        {
            player.Changed += Update;
            Update();
        };
        Unloaded += (_, _) => player.Changed -= Update;
    }

    public void Update()
    {
        var current = isCurrentEpisode();
        back.IsEnabled = forward.IsEnabled = current;
        // Play's glyph sits right of centre in the font, so it moves back a little inside the circle.
        var playing = current && (player.IsPlaying || (player.IsLoading && player.PlayWhenReady));
        playGlyph.Glyph = playing ? "" : "";
        playGlyph.Margin = new Thickness(playing ? 0 : playGlyph.FontSize * 0.12, 0, 0, 0);
        speed.Content = PodcastPlayer.SpeedLabel(player.Rate);
    }

    static Brush Resource(string key) => (Brush)Application.Current.Resources[key];

    static Button Plain(UIElement content, Action action)
    {
        var button = new Button
        {
            Content = content,
            Padding = new Thickness(4),
            Background = new SolidColorBrush(Colors.Transparent),
            BorderThickness = new Thickness(0),
            VerticalAlignment = VerticalAlignment.Center,
        };
        button.Click += (_, _) => action();
        return button;
    }
}
