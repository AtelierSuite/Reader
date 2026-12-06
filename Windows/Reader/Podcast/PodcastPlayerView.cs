using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using Reader.Engine;

namespace Reader;

public sealed record TranscriptSegment(double Start, string Text, string? Speaker);

/// What the reader shows for a podcast episode: the artwork beside its details and the shared player's
/// controls, above the episode's notes or its transcript.
public sealed class PodcastPlayerView : Grid
{
    public event Action<string>? OpenLink;

    readonly ContentItem article;
    readonly EngineClient engine;
    readonly PodcastPlayer player = PodcastPlayer.Shared;
    readonly PodcastDownloads downloads = PodcastDownloads.Shared;
    readonly ScrollViewer scroll;
    readonly Image artwork = new() { Stretch = Stretch.UniformToFill };
    readonly TextBlock feedTitle;
    readonly PodcastScrubber scrubber = new() { Visibility = Visibility.Collapsed };
    readonly PodcastPlaybackControls controls;
    readonly StackPanel downloadControl = new() { Orientation = Orientation.Horizontal, Spacing = 8 };
    readonly ToggleButton transcriptToggle;
    readonly StackPanel notes = new() { Spacing = 14 };
    readonly StackPanel transcriptPanel = new() { Spacing = 10, Visibility = Visibility.Collapsed };
    readonly StackPanel transcriptRows = new() { Spacing = 10 };
    readonly TextBox transcriptSearch;
    readonly DispatcherQueueTimer followTimer;

    Uri? audioUrl;
    string? artworkUrl;
    double duration;
    string? downloadsFolder;
    List<TranscriptSegment> transcript = [];
    readonly List<TextBlock> segmentBlocks = [];
    int activeSegment = -1;

    public PodcastPlayerView(ContentItem article, EngineClient engine)
    {
        this.article = article;
        this.engine = engine;

        feedTitle = new TextBlock { Text = article.FeedTitle, Foreground = Resource("TextFillColorSecondaryBrush"), TextTrimming = TextTrimming.CharacterEllipsis };
        controls = new PodcastPlaybackControls(() => player.Holds(article), () => Start());
        transcriptToggle = new ToggleButton
        {
            Content = Labelled("", Loc.T("Podcast", "Transcripts.Title")),
            IsEnabled = false,
        };
        transcriptToggle.Click += (_, _) => ShowTranscript(transcriptToggle.IsChecked == true);

        var artFrame = new Border
        {
            Width = 200,
            Height = 200,
            CornerRadius = new CornerRadius(16),
            Background = Resource("ControlFillColorSecondaryBrush"),
            Child = artwork,
            Translation = new System.Numerics.Vector3(0, 0, 24),
            Shadow = new ThemeShadow(),
            VerticalAlignment = VerticalAlignment.Center,
        };

        var details = new StackPanel { Spacing = 16, VerticalAlignment = VerticalAlignment.Center };
        var titles = new StackPanel { Spacing = 4 };
        titles.Children.Add(new TextBlock
        {
            Text = article.Title,
            FontSize = 22,
            FontWeight = FontWeights.Bold,
            TextWrapping = TextWrapping.Wrap,
            MaxLines = 3,
            TextTrimming = TextTrimming.CharacterEllipsis,
            IsTextSelectionEnabled = true,
        });
        titles.Children.Add(feedTitle);
        details.Children.Add(titles);
        details.Children.Add(scrubber);
        details.Children.Add(controls);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        actions.Children.Add(downloadControl);
        actions.Children.Add(transcriptToggle);
        details.Children.Add(actions);

        var header = new Grid { ColumnSpacing = 28 };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.Children.Add(artFrame);
        SetColumn(details, 1);
        header.Children.Add(details);

        transcriptSearch = new TextBox { PlaceholderText = Loc.T("Podcast", "Transcript.Search") };
        transcriptSearch.TextChanged += (_, _) => FilterTranscript();
        transcriptPanel.Children.Add(transcriptSearch);
        transcriptPanel.Children.Add(transcriptRows);

        var stack = new StackPanel { Spacing = 24, Padding = new Thickness(32), MaxWidth = 820 };
        stack.Children.Add(header);
        stack.Children.Add(notes);
        stack.Children.Add(transcriptPanel);
        scroll = new ScrollViewer { Content = stack, HorizontalScrollMode = ScrollMode.Disabled, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
        // A fixed width keeps the header from shifting when the notes give way to the transcript.
        scroll.SizeChanged += (_, e) => stack.Width = Math.Min(e.NewSize.Width, 820);
        Children.Add(scroll);

        followTimer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        followTimer.Interval = TimeSpan.FromMilliseconds(500);
        followTimer.Tick += (_, _) => FollowTranscript(scrollToActive: true);

        Loaded += OnLoaded;
        Unloaded += OnUnloaded;
    }

    static Brush Resource(string key) => (Brush)Application.Current.Resources[key];

    static StackPanel Labelled(string glyph, string text)
    {
        var label = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        label.Children.Add(new FontIcon { Glyph = glyph, FontSize = 14 });
        label.Children.Add(new TextBlock { Text = text });
        return label;
    }

    async void OnLoaded(object sender, RoutedEventArgs e)
    {
        player.Changed += OnPlayerChanged;
        player.Seeked += OnSeeked;
        downloads.Changed += OnDownloadChanged;
        UpdatePlayback();
        var result = await engine.Call("podcastEpisode", new JsonObject { ["id"] = article.Id });
        if (!result.Ok || !IsLoaded) return;
        var episode = result.Result;
        audioUrl = Uri.TryCreate(Json.String(episode, "audioURL") ?? article.AudioUrl, UriKind.Absolute, out var url) ? url : null;
        duration = episode.TryGetProperty("duration", out var length) && length.ValueKind == JsonValueKind.Number ? length.GetDouble() : 0;
        artworkUrl = Json.String(episode, "artworkURL");
        artwork.Source = FeedIcons.Image(artworkUrl, 400);
        if (Json.String(episode, "feedTitle") is { Length: > 0 } title) feedTitle.Text = title;
        downloadsFolder = Json.String(episode, "downloadsFolder");
        downloads.Remember(article.Id, Json.String(episode, "downloadPath"));
        UpdateDownload();

        if (episode.TryGetProperty("notes", out var blocks) && blocks.GetArrayLength() > 0)
        {
            notes.Children.Add(new Border { Height = 1, Background = Resource("DividerStrokeColorDefaultBrush") });
            foreach (var element in ContentRenderer.Blocks(blocks, link => OpenLink?.Invoke(link))) notes.Children.Add(element);
        }
        if (!SetTranscript(episode.GetProperty("transcript")))
        {
            var loaded = await engine.Job("loadPublisherTranscript", new JsonObject { ["id"] = article.Id });
            if (loaded.Ok && IsLoaded) SetTranscript(loaded.Result);
        }
    }

    void OnUnloaded(object sender, RoutedEventArgs e)
    {
        player.Changed -= OnPlayerChanged;
        player.Seeked -= OnSeeked;
        downloads.Changed -= OnDownloadChanged;
        followTimer.Stop();
    }

    void Start(double startAt = 0)
    {
        var local = downloads.CompletedPath(article.Id);
        var source = local != null && File.Exists(local) ? new Uri(local) : audioUrl;
        if (source == null) return;
        player.Play(article, source, feedTitle.Text, artworkUrl, duration, startAt);
    }

    void OnPlayerChanged() => UpdatePlayback();

    void OnSeeked() => FollowTranscript(scrollToActive: true);

    void UpdatePlayback()
    {
        var current = player.Holds(article);
        scrubber.Visibility = current ? Visibility.Visible : Visibility.Collapsed;
        controls.Update();
        if (current && player.IsPlaying && transcript.Count > 0) followTimer.Start();
        else followTimer.Stop();
        FollowTranscript(scrollToActive: false);
    }

    // MARK: - Download

    void OnDownloadChanged(long id)
    {
        if (id == article.Id) UpdateDownload();
    }

    void UpdateDownload()
    {
        downloadControl.Children.Clear();
        if (downloads.Progress(article.Id) is { } progress)
        {
            downloadControl.Children.Add(new ProgressBar { Width = 100, Value = progress * 100, VerticalAlignment = VerticalAlignment.Center });
            var cancel = new Button { Content = Loc.T("Shared.Cancel") };
            cancel.Click += (_, _) => downloads.Cancel(article.Id);
            downloadControl.Children.Add(cancel);
        }
        else if (downloads.CompletedPath(article.Id) != null)
        {
            var downloaded = new Button { Content = Labelled("", Loc.T("Podcast", "Downloaded")) };
            downloaded.Click += (_, _) => ConfirmDelete(downloaded);
            downloadControl.Children.Add(downloaded);
        }
        else
        {
            var download = new Button { Content = Labelled("", Loc.T("Podcast", "Download")), IsEnabled = audioUrl != null && downloadsFolder != null };
            download.Click += (_, _) =>
            {
                if (audioUrl != null && downloadsFolder != null) downloads.Start(article.Id, audioUrl, downloadsFolder, engine);
            };
            downloadControl.Children.Add(download);
        }
    }

    void ConfirmDelete(FrameworkElement anchor)
    {
        var flyout = new Flyout();
        var content = new StackPanel { Spacing = 12, MaxWidth = 280 };
        content.Children.Add(new TextBlock { Text = Loc.T("Podcast", "DeleteDownload"), FontWeight = FontWeights.SemiBold });
        content.Children.Add(new TextBlock { Text = Loc.T("Podcast", "DeleteDownload.Message"), TextWrapping = TextWrapping.Wrap });
        var delete = new Button { Content = Loc.T("Podcast", "DeleteDownload.Confirm"), HorizontalAlignment = HorizontalAlignment.Right };
        delete.Click += async (_, _) =>
        {
            flyout.Hide();
            if (player.Holds(article) && downloads.CompletedPath(article.Id) != null) player.Stop();
            if (downloadsFolder != null) await downloads.Delete(article.Id, downloadsFolder, engine);
        };
        content.Children.Add(delete);
        flyout.Content = content;
        flyout.ShowAt(anchor);
    }

    // MARK: - Transcript

    bool SetTranscript(JsonElement segments)
    {
        if (segments.ValueKind != JsonValueKind.Array || segments.GetArrayLength() == 0) return false;
        transcript = segments.EnumerateArray().Select(segment => new TranscriptSegment(
            segment.GetProperty("start").GetDouble(),
            segment.GetProperty("text").GetString() ?? "",
            Json.String(segment, "speaker"))).ToList();
        transcriptToggle.IsEnabled = true;
        FilterTranscript();
        UpdatePlayback();
        return true;
    }

    void ShowTranscript(bool show)
    {
        transcriptPanel.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        notes.Visibility = show ? Visibility.Collapsed : Visibility.Visible;
        if (show) FollowTranscript(scrollToActive: true);
    }

    /// Searching narrows the transcript to the blocks that mention the term.
    void FilterTranscript()
    {
        transcriptRows.Children.Clear();
        segmentBlocks.Clear();
        activeSegment = -1;
        var term = transcriptSearch.Text.Trim();
        string? lastSpeaker = null;
        for (var index = 0; index < transcript.Count; index++)
        {
            var segment = transcript[index];
            var matches = term.Length == 0 || segment.Text.Contains(term, StringComparison.CurrentCultureIgnoreCase);
            if (segment.Speaker is { } speaker && matches && (term.Length > 0 || speaker != lastSpeaker))
            {
                transcriptRows.Children.Add(new TextBlock
                {
                    Text = speaker,
                    Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
                    FontWeight = FontWeights.SemiBold,
                    Foreground = Resource("TextFillColorSecondaryBrush"),
                    Margin = new Thickness(0, index == 0 ? 0 : 8, 0, 0),
                });
            }
            lastSpeaker = segment.Speaker;
            var block = new TextBlock
            {
                Text = segment.Text,
                FontWeight = FontWeights.SemiBold,
                TextWrapping = TextWrapping.Wrap,
                LineHeight = 22,
                Opacity = 0.4,
                Visibility = matches ? Visibility.Visible : Visibility.Collapsed,
            };
            var start = segment.Start;
            block.Tapped += (_, _) =>
            {
                if (transcriptSearch.Text.Length > 0) transcriptSearch.Text = "";
                if (player.Holds(article)) player.Seek(start);
                else Start(start);
            };
            segmentBlocks.Add(block);
            transcriptRows.Children.Add(block);
        }
        FollowTranscript(scrollToActive: false);
    }

    void FollowTranscript(bool scrollToActive)
    {
        if (segmentBlocks.Count == 0) return;
        var time = player.Holds(article) ? player.CurrentTime : -1;
        var active = -1;
        int low = 0, high = transcript.Count - 1;
        while (low <= high)
        {
            var middle = (low + high) / 2;
            if (transcript[middle].Start <= time)
            {
                active = middle;
                low = middle + 1;
            }
            else
            {
                high = middle - 1;
            }
        }
        if (active == activeSegment) return;
        if (activeSegment >= 0) segmentBlocks[activeSegment].Opacity = 0.4;
        activeSegment = active;
        if (active < 0) return;
        segmentBlocks[active].Opacity = 1;
        if (scrollToActive && transcriptPanel.Visibility == Visibility.Visible && transcriptSearch.Text.Length == 0)
        {
            segmentBlocks[active].StartBringIntoView(new BringIntoViewOptions { VerticalAlignmentRatio = 0.5, AnimationDesired = true });
        }
    }
}
