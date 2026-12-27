using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Dispatching;
using Reader.Engine;
using Windows.Media;
using Windows.Media.Core;
using Windows.Media.Playback;
using Windows.Storage.Streams;

namespace Reader;

/// The app-wide podcast player, as the Apple apps' AudioPlayer.
public sealed class PodcastPlayer
{
    public static PodcastPlayer Shared { get; } = new();

    public static readonly double[] SpeedPresets = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];
    const string SpeedKey = "Podcast.PlaybackSpeed";

    public ContentItem? Article { get; private set; }
    public string? FeedTitle { get; private set; }
    public string? ArtworkUrl { get; private set; }
    public bool IsPlaying { get; private set; }
    public bool IsLoading { get; private set; }
    public bool PlayWhenReady { get; private set; }
    public double Duration { get; private set; }
    public double Rate { get; private set; } = 1;
    public double CurrentTime => player?.PlaybackSession.Position.TotalSeconds ?? 0;

    public event Action? Changed;
    public event Action? Seeked;
    public event Action<ContentItem>? ShowArticleRequested;

    MediaPlayer? player;
    EngineClient? engine;
    DispatcherQueue? queue;
    double? pendingSeek;

    public bool Holds(ContentItem item) => Article?.Id == item.Id;

    public async void Configure(EngineClient engine, DispatcherQueue queue)
    {
        this.engine = engine;
        this.queue = queue;
        var result = await engine.Call("defaults", new JsonObject { ["keys"] = new JsonArray(SpeedKey) });
        if (result.Ok && result.Result.TryGetProperty(SpeedKey, out var value) && value.ValueKind == JsonValueKind.Number && value.GetDouble() > 0)
        {
            Rate = value.GetDouble();
        }
    }

    public void RequestShowArticle()
    {
        if (Article != null) ShowArticleRequested?.Invoke(Article);
    }

    public void Play(ContentItem article, Uri source, string feedTitle, string? artworkUrl, double duration, double startAt = 0)
    {
        TearDown();
        YouTubeSession.Shared.Stop();
        Article = article;
        FeedTitle = feedTitle;
        ArtworkUrl = artworkUrl;
        Duration = duration;
        IsLoading = true;
        PlayWhenReady = true;
        pendingSeek = startAt > 0 ? startAt : null;

        var media = new MediaPlayer { AutoPlay = false, AudioCategory = MediaPlayerAudioCategory.Media };
        media.CommandManager.NextBehavior.EnablingRule = MediaCommandEnablingRule.Never;
        media.CommandManager.PreviousBehavior.EnablingRule = MediaCommandEnablingRule.Never;
        var item = new MediaPlaybackItem(MediaSource.CreateFromUri(source));
        var display = item.GetDisplayProperties();
        display.Type = MediaPlaybackType.Music;
        display.MusicProperties.Title = article.Title;
        display.MusicProperties.Artist = feedTitle;
        if (Uri.TryCreate(artworkUrl, UriKind.Absolute, out var artwork))
        {
            display.Thumbnail = RandomAccessStreamReference.CreateFromUri(artwork);
        }
        item.ApplyDisplayProperties(display);
        media.MediaOpened += (sender, _) => OnMain(() =>
        {
            if (player != sender) return;
            IsLoading = false;
            var natural = sender.PlaybackSession.NaturalDuration.TotalSeconds;
            if (natural > 0) Duration = natural;
            if (pendingSeek is { } seek) sender.PlaybackSession.Position = TimeSpan.FromSeconds(seek);
            pendingSeek = null;
            sender.PlaybackSession.PlaybackRate = Rate;
            if (PlayWhenReady) sender.Play();
            IsPlaying = PlayWhenReady;
            Changed?.Invoke();
        });
        media.MediaEnded += (sender, _) => OnMain(() =>
        {
            if (player != sender) return;
            IsPlaying = false;
            Seeked?.Invoke();
            Changed?.Invoke();
        });
        media.MediaFailed += (sender, _) => OnMain(() =>
        {
            if (player != sender) return;
            TearDown();
            Changed?.Invoke();
        });
        // Media keys and the system's media flyout play and pause the player directly.
        media.PlaybackSession.PlaybackStateChanged += (session, _) => OnMain(() =>
        {
            if (player?.PlaybackSession != session || IsLoading) return;
            var playing = session.PlaybackState is MediaPlaybackState.Playing or MediaPlaybackState.Buffering or MediaPlaybackState.Opening;
            if (playing == IsPlaying) return;
            IsPlaying = playing;
            Changed?.Invoke();
        });
        player = media;
        media.Source = item;
        Changed?.Invoke();
    }

    public void TogglePlayPause()
    {
        if (player == null) return;
        if (IsLoading)
        {
            PlayWhenReady = !PlayWhenReady;
            Changed?.Invoke();
            return;
        }
        if (IsPlaying)
        {
            player.Pause();
        }
        else
        {
            // Resuming after the episode ended starts it over.
            if (Duration > 0 && CurrentTime >= Duration - 0.5) Seek(0);
            player.PlaybackSession.PlaybackRate = Rate;
            player.Play();
        }
        IsPlaying = !IsPlaying;
        Changed?.Invoke();
    }

    public void Seek(double time)
    {
        if (player == null) return;
        if (IsLoading) pendingSeek = time;
        else player.PlaybackSession.Position = TimeSpan.FromSeconds(Math.Clamp(time, 0, Math.Max(Duration, 0)));
        Seeked?.Invoke();
    }

    public void SkipForward() => Seek(Math.Min(CurrentTime + 30, Duration));

    public void SkipBackward() => Seek(Math.Max(CurrentTime - 15, 0));

    public void SetRate(double rate)
    {
        Rate = rate;
        _ = engine?.Call("setDefault", new JsonObject { ["key"] = SpeedKey, ["value"] = rate });
        if (player != null && IsPlaying) player.PlaybackSession.PlaybackRate = rate;
        Changed?.Invoke();
    }

    public void Stop()
    {
        if (player == null && Article == null) return;
        TearDown();
        Changed?.Invoke();
    }

    void TearDown()
    {
        if (player is { } media)
        {
            player = null;
            media.Pause();
            media.Dispose();
        }
        Article = null;
        FeedTitle = ArtworkUrl = null;
        IsPlaying = IsLoading = false;
        Duration = 0;
        pendingSeek = null;
    }

    void OnMain(Action action)
    {
        if (queue == null || queue.HasThreadAccess) action();
        else queue.TryEnqueue(() => action());
    }

    public static string SpeedLabel(double speed) =>
        speed == Math.Floor(speed) ? $"{(int)speed}×" : $"{speed.ToString("0.##", System.Globalization.CultureInfo.CurrentCulture)}×";
}
