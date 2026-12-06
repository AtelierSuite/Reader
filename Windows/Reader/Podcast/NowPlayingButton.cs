using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;

namespace Reader;

/// The title bar's mini player, for whichever of the podcast or YouTube player is active, so playback
/// stays reachable after leaving its page.
public sealed class NowPlayingButton : Button
{
    readonly PodcastPlayer player = PodcastPlayer.Shared;
    readonly YouTubeSession session = YouTubeSession.Shared;
    readonly Border artworkFrame = new() { Height = 22, CornerRadius = new CornerRadius(5) };
    readonly Image artwork = new() { Stretch = Stretch.UniformToFill };
    readonly ProgressRing progress = new() { Width = 16, Height = 16, IsIndeterminate = false, Minimum = 0, Maximum = 1 };
    readonly DispatcherQueueTimer timer;
    string? shownArtwork;

    public NowPlayingButton()
    {
        Padding = new Thickness(6, 4, 6, 4);
        Background = new SolidColorBrush(Colors.Transparent);
        BorderThickness = new Thickness(0);
        VerticalAlignment = VerticalAlignment.Center;
        Visibility = Visibility.Collapsed;
        artworkFrame.Child = artwork;
        progress.Background = Resource("ControlStrongStrokeColorDisabledBrush");
        var face = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        face.Children.Add(artworkFrame);
        face.Children.Add(progress);
        Content = face;
        ToolTipService.SetToolTip(this, Loc.T("Mac", "Player.NowPlaying"));
        Flyout = new Flyout { Placement = FlyoutPlacementMode.BottomEdgeAlignedRight };
        Flyout.Opening += (_, _) => ((Flyout)Flyout).Content = player.Article != null ? PodcastControls() : VideoControls();

        timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        timer.Interval = TimeSpan.FromSeconds(1);
        timer.Tick += (_, _) => UpdateProgress();
        player.Changed += Update;
        session.Changed += Update;
        session.TimeChanged += UpdateProgress;
    }

    bool HasVideo => player.Article == null && session.WebView != null && session.Article != null;

    void Update()
    {
        string? artworkUrl;
        double ratio;
        bool playing;
        if (player.Article != null)
        {
            (artworkUrl, ratio, playing) = (player.ArtworkUrl, 1, player.IsPlaying);
        }
        else if (HasVideo)
        {
            (artworkUrl, ratio, playing) = (session.Article!.ImageUrl, 16.0 / 9, session.IsPlaying);
        }
        else
        {
            Visibility = Visibility.Collapsed;
            Flyout.Hide();
            timer.Stop();
            return;
        }
        Visibility = Visibility.Visible;
        artworkFrame.Width = 22 * ratio;
        if (shownArtwork != artworkUrl)
        {
            shownArtwork = artworkUrl;
            artwork.Source = FeedIcons.Image(artworkUrl, 96);
        }
        if (playing) timer.Start();
        else timer.Stop();
        UpdateProgress();
    }

    void UpdateProgress()
    {
        var (time, duration) = player.Article != null ? (player.CurrentTime, player.Duration) : (session.CurrentTime, session.Duration);
        progress.Value = duration > 0 ? Math.Clamp(time / duration, 0, 1) : 0;
    }

    static Brush Resource(string key) => (Brush)Application.Current.Resources[key];

    static StackPanel Heading(string? artworkUrl, double width, double height, string? title, string? subtitle)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12 };
        row.Children.Add(new Border
        {
            Width = width,
            Height = height,
            CornerRadius = new CornerRadius(height > 54 ? 10 : 8),
            Background = Resource("ControlFillColorSecondaryBrush"),
            Child = new Image { Source = FeedIcons.Image(artworkUrl, 192), Stretch = Stretch.UniformToFill },
        });
        var text = new StackPanel { Spacing = 2, VerticalAlignment = VerticalAlignment.Center, Width = 340 - 36 - 12 - width };
        text.Children.Add(new TextBlock { Text = title ?? "", FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap, MaxLines = 2, TextTrimming = TextTrimming.CharacterEllipsis });
        text.Children.Add(new TextBlock { Text = subtitle ?? "", Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"], Foreground = Resource("TextFillColorSecondaryBrush"), TextTrimming = TextTrimming.CharacterEllipsis });
        row.Children.Add(text);
        return row;
    }

    HyperlinkButton ShowButton(string key, Action show)
    {
        var button = new HyperlinkButton { Content = Loc.T("Mac", key), HorizontalAlignment = HorizontalAlignment.Center };
        button.Click += (_, _) =>
        {
            Flyout.Hide();
            show();
        };
        return button;
    }

    UIElement PodcastControls()
    {
        var panel = new StackPanel { Spacing = 14, Width = 304 };
        panel.Children.Add(Heading(player.ArtworkUrl, 56, 56, player.Article?.Title, player.FeedTitle));
        panel.Children.Add(new PodcastScrubber());
        panel.Children.Add(new PodcastPlaybackControls(() => true, () => { }, playSize: 44) { HorizontalAlignment = HorizontalAlignment.Center });
        panel.Children.Add(ShowButton("Player.ShowEpisode", player.RequestShowArticle));
        return panel;
    }

    UIElement VideoControls()
    {
        var panel = new StackPanel { Spacing = 14, Width = 304 };
        panel.Children.Add(Heading(session.Article?.ImageUrl, 96, 54, session.Article?.Title, session.Article?.FeedTitle));
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 28, HorizontalAlignment = HorizontalAlignment.Center };
        var playGlyph = new FontIcon { Glyph = session.IsPlaying ? "" : "", FontSize = 18 };
        var playFace = new Grid { Width = 44, Height = 44 };
        playFace.Children.Add(new Microsoft.UI.Xaml.Shapes.Ellipse { Fill = Resource("TextFillColorPrimaryBrush"), Opacity = 0.14 });
        playFace.Children.Add(playGlyph);
        var play = new Button { Content = playFace, Padding = new Thickness(4), Background = new SolidColorBrush(Colors.Transparent), BorderThickness = new Thickness(0) };
        play.Click += (_, _) =>
        {
            session.TogglePlayPause();
            playGlyph.Glyph = session.IsPlaying ? "" : "";
        };
        var stop = new Button { Content = new FontIcon { Glyph = "", FontSize = 18 }, Padding = new Thickness(8), Background = new SolidColorBrush(Colors.Transparent), BorderThickness = new Thickness(0), VerticalAlignment = VerticalAlignment.Center };
        stop.Click += (_, _) =>
        {
            Flyout.Hide();
            session.Stop();
            Update();
        };
        buttons.Children.Add(play);
        buttons.Children.Add(stop);
        panel.Children.Add(buttons);
        panel.Children.Add(ShowButton("Player.ShowVideo", session.RequestShowArticle));
        return panel;
    }
}
