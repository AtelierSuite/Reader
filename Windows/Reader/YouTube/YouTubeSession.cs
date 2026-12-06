using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.Web.WebView2.Core;
using Reader.Engine;

namespace Reader;

public sealed record YouTubeChapter(string Title, double StartTime)
{
    public string Timestamp => YouTubeSession.FormatTime(StartTime);
}

public sealed class YouTubeSession
{
    public static YouTubeSession Shared { get; } = new();

    public ContentItem? Article { get; private set; }
    public WebView2? WebView { get; private set; }
    public bool IsPlaying { get; private set; }
    public bool IsAd { get; private set; }
    public bool IsAdSkippable { get; private set; }
    public bool IsPagePiP { get; private set; }
    public bool IsReady { get; private set; }
    public double CurrentTime { get; private set; }
    public double Duration { get; private set; }
    public double AspectRatio { get; private set; } = 16.0 / 9;
    public IReadOnlyList<YouTubeChapter> Chapters { get; private set; } = [];
    public string? Description { get; private set; }

    public event Action? Changed;
    public event Action? TimeChanged;
    public event Action<ContentItem>? ShowArticleRequested;

    EngineClient? engine;
    JsonElement player;
    double? resumePosition;
    DispatcherQueueTimer? kickTimer;
    DateTime kickStarted;
    int kickAttempts;
    int chapterRetries;
    bool chaptersLoaded;

    static Task<CoreWebView2Environment>? environment;

    public bool Holds(ContentItem item) => Article?.Url == item.Url;

    public void RequestShowArticle()
    {
        if (Article != null) ShowArticleRequested?.Invoke(Article);
    }

    public WebView2 Adopt(ContentItem item, EngineClient engine)
    {
        this.engine = engine;
        if (Article != null && !Holds(item)) TearDown();
        Article = item;
        if (WebView != null) return WebView;
        PodcastPlayer.Shared.Stop();
        var webView = new WebView2
        {
            DefaultBackgroundColor = Microsoft.UI.Colors.Black,
            // The reader's own layer takes the mouse, as on the Mac, so the page never does.
            IsHitTestVisible = false,
        };
        WebView = webView;
        webView.Loaded += async (_, _) =>
        {
            if (webView.CoreWebView2 == null && WebView == webView) await Initialize(webView, item);
        };
        return webView;
    }

    async Task Initialize(WebView2 webView, ContentItem item)
    {
        if (engine == null) return;
        var result = await engine.Call("youTubePlayer", new JsonObject { ["id"] = item.Id });
        if (!result.Ok || WebView != webView) return;
        player = result.Result.Clone();
        resumePosition = player.GetProperty("resumePosition").ValueKind == JsonValueKind.Number ? player.GetProperty("resumePosition").GetDouble() : null;
        Description = Json.String(player, "description");
        Changed?.Invoke();

        environment ??= CoreWebView2Environment.CreateWithOptionsAsync(
            null,
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SakuraRSS", "WebView2"),
            new CoreWebView2EnvironmentOptions { AdditionalBrowserArguments = "--autoplay-policy=no-user-gesture-required" }).AsTask();
        await webView.EnsureCoreWebView2Async(await environment);
        if (WebView != webView) return;
        var core = webView.CoreWebView2;
        core.Settings.UserAgent = player.GetProperty("userAgent").GetString();
        core.Settings.AreDefaultContextMenusEnabled = false;
        core.Settings.IsStatusBarEnabled = false;
        core.Settings.IsZoomControlEnabled = false;
        core.Settings.AreBrowserAcceleratorKeysEnabled = false;
#if !DEBUG
        core.Settings.AreDevToolsEnabled = false;
#endif
        await EnsureConsentCookie(core);

        await core.AddScriptToExecuteOnDocumentCreatedAsync(MainFrameOnly(MessageHandlerShim));
        foreach (var script in player.GetProperty("documentStart").EnumerateArray())
        {
            await core.AddScriptToExecuteOnDocumentCreatedAsync(MainFrameOnly(script.GetString() ?? ""));
        }
        foreach (var script in player.GetProperty("documentEnd").EnumerateArray())
        {
            await core.AddScriptToExecuteOnDocumentCreatedAsync(MainFrameOnly(AtDocumentEnd(script.GetString() ?? "")));
        }
        core.WebMessageReceived += OnMessage;
        core.NewWindowRequested += (_, e) => e.Handled = true;
        core.NavigationStarting += OnNavigationStarting;
        core.NavigationCompleted += (sender, e) =>
        {
            Log($"navigated {core.Source} ok={e.IsSuccess} status={e.HttpStatusCode}");
            _ = core.ExecuteScriptAsync(player.GetProperty("styles").GetString());
            _ = core.ExecuteScriptAsync(UnmuteScript);
            if (!chaptersLoaded) _ = ExtractChapters(core);
        };
        if (Uri.TryCreate(item.Url, UriKind.Absolute, out var url)) core.Navigate(Normalized(url).AbsoluteUri);
        BeginAutoplayKick(webView);
    }

    async Task EnsureConsentCookie(CoreWebView2 core)
    {
        var pair = player.GetProperty("consentCookie").GetString() ?? "";
        var name = pair.Split('=')[0];
        var value = pair[(name.Length + 1)..];
        var cookies = await core.CookieManager.GetCookiesAsync("https://www.youtube.com");
        if (cookies.Any(cookie => cookie.Name == name && !cookie.Value.StartsWith("CAA"))) return;
        var cookie = core.CookieManager.CreateCookie(name, value, ".youtube.com", "/");
        cookie.IsSecure = true;
        cookie.Expires = DateTimeOffset.UtcNow.AddYears(1).ToUnixTimeSeconds();
        core.CookieManager.AddOrUpdateCookie(cookie);
    }

    // The scripts post to WebKit's message handlers; WebView2 has a single channel instead.
    const string MessageHandlerShim = """
        (function() {
            if (window.webkit && window.webkit.messageHandlers) return;
            var handlers = {};
            ['ytPiP', 'ytPlayback', 'ytDebug'].forEach(function(name) {
                handlers[name] = { postMessage: function(body) {
                    try { window.chrome.webview.postMessage({ name: name, body: body }); } catch (error) {}
                } };
            });
            window.webkit = { messageHandlers: handlers };
        })();
        """;

    // WebKit injected these into the main frame only; WebView2 also runs them in every frame.
    static string MainFrameOnly(string script) => "if (window.top === window) {\n" + script + "\n}";

    static string AtDocumentEnd(string script) =>
        "(function() { var run = function() {\n" + script + "\n};"
        + " if (document.readyState === 'loading') { document.addEventListener('DOMContentLoaded', run, { once: true }); }"
        + " else { run(); } })();";

    const string UnmuteScript = """
        (function() {
            function unmute() {
                var video = document.querySelector('video');
                if (video) { video.muted = false; }
                var player = document.getElementById('movie_player');
                if (player && typeof player.unMute === 'function') {
                    player.unMute();
                    if (typeof player.setVolume === 'function'
                        && typeof player.getVolume === 'function'
                        && player.getVolume() === 0) {
                        player.setVolume(100);
                    }
                }
            }
            unmute();
            var observer = new MutationObserver(function() { unmute(); });
            observer.observe(document.body, { childList: true, subtree: true });
            setTimeout(function() { observer.disconnect(); }, 5000);
        })();
        """;

    static readonly string[] allowedDomains = ["youtube.com", "youtu.be", "google.com"];

    void OnNavigationStarting(CoreWebView2 sender, CoreWebView2NavigationStartingEventArgs e)
    {
        Log($"navigating {e.Uri}");
        if (!Uri.TryCreate(e.Uri, UriKind.Absolute, out var url) || url.Scheme is not ("http" or "https"))
        {
            e.Cancel = url?.Scheme is not ("about" or "data");
            return;
        }
        var host = url.Host.ToLowerInvariant();
        if (!allowedDomains.Any(domain => host == domain || host.EndsWith("." + domain)))
        {
            e.Cancel = true;
            return;
        }
        var normalized = Normalized(url);
        if (normalized != url)
        {
            e.Cancel = true;
            sender.Navigate(normalized.AbsoluteUri);
        }
    }

    public static Uri Normalized(Uri url)
    {
        var prefix = new[] { "/shorts/", "/live/" }.FirstOrDefault(url.AbsolutePath.StartsWith);
        if (prefix == null) return url;
        var videoId = url.AbsolutePath[prefix.Length..].Split('/')[0];
        if (videoId.Length == 0) return url;
        var query = url.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries).Where(item => !item.StartsWith("v="));
        return new UriBuilder(url) { Path = "/watch", Query = string.Join('&', query.Prepend($"v={Uri.EscapeDataString(videoId)}")) }.Uri;
    }

    void OnMessage(CoreWebView2 sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        JsonElement message;
        try { message = JsonDocument.Parse(e.WebMessageAsJson).RootElement; }
        catch { return; }
        var name = Json.String(message, "name");
        if (!message.TryGetProperty("body", out var body)) return;
        switch (name)
        {
            case "ytDebug":
                Log($"JS {body}");
                break;
            case "ytPiP":
                IsPagePiP = body.ValueKind == JsonValueKind.String && body.GetString() == "enter";
                Changed?.Invoke();
                break;
            case "ytPlayback":
                Log($"event {body}");
                Apply(body);
                break;
        }
    }

    static readonly Lock logLock = new();

    [Conditional("DEBUG")]
    static void Log(string line)
    {
        lock (logLock)
        {
            try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "Reader-youtube.txt"), $"{DateTime.Now:HH:mm:ss.fff} {line}\n"); }
            catch { }
        }
    }

    static double? Number(JsonElement e, string name) =>
        e.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.Number ? value.GetDouble() : null;

    void Apply(JsonElement e)
    {
        var kind = Json.String(e, "event");
        if (kind == null) return;
        var becameReady = !IsReady;
        IsReady = true;
        var time = Number(e, "currentTime");
        var duration = Number(e, "duration");
        switch (kind)
        {
            case "play" or "playing":
                IsPlaying = true;
                if (time is { } playTime) CurrentTime = playTime;
                if (duration is > 0) Duration = duration.Value;
                break;
            case "pause" or "buffering" or "seek" or "time":
                if (kind == "pause") IsPlaying = false;
                if (time is { } current) CurrentTime = current;
                break;
            case "ended":
                IsPlaying = false;
                break;
            case "duration":
                if (duration is > 0) Duration = duration.Value;
                break;
            case "meta":
                if (duration is > 0) Duration = duration.Value;
                var width = Number(e, "videoWidth") ?? 0;
                var height = Number(e, "videoHeight") ?? 0;
                if (width > 0 && height > 0 && Math.Abs(width / height - AspectRatio) > 0.01) AspectRatio = width / height;
                break;
            case "ad":
                IsAd = e.TryGetProperty("isAd", out var isAd) && isAd.ValueKind == JsonValueKind.True;
                IsAdSkippable = e.TryGetProperty("adSkippable", out var skippable) && skippable.ValueKind == JsonValueKind.True;
                break;
        }
        if (becameReady && resumePosition is { } resume)
        {
            resumePosition = null;
            Seek(resume);
        }
        if (kind is "time" or "seek") TimeChanged?.Invoke();
        else
        {
            TimeChanged?.Invoke();
            Changed?.Invoke();
        }
    }

    void BeginAutoplayKick(WebView2 webView)
    {
        kickAttempts = 180;
        kickStarted = DateTime.UtcNow;
        kickTimer?.Stop();
        kickTimer = webView.DispatcherQueue.CreateTimer();
        kickTimer.IsRepeating = false;
        kickTimer.Tick += async (_, _) =>
        {
            if (kickAttempts <= 0 || WebView != webView || webView.CoreWebView2 == null) return;
            if (DateTime.UtcNow - kickStarted > TimeSpan.FromSeconds(90)) return;
            kickAttempts--;
            string status;
            try { status = await webView.CoreWebView2.ExecuteScriptAsync(player.GetProperty("autoplayKick").GetString()); }
            catch { return; }
            if (status is "\"done\"" or "\"suppressed\"") return;
            ScheduleKick();
        };
        ScheduleKick();
    }

    void ScheduleKick()
    {
        if (kickTimer == null) return;
        kickTimer.Interval = DateTime.UtcNow - kickStarted < TimeSpan.FromSeconds(15) ? TimeSpan.FromMilliseconds(500) : TimeSpan.FromSeconds(2);
        kickTimer.Start();
    }

    async Task ExtractChapters(CoreWebView2 core)
    {
        while (!chaptersLoaded)
        {
            string json;
            try { json = await core.ExecuteScriptAsync(player.GetProperty("extractChapters").GetString()); }
            catch { return; }
            var parsed = new List<YouTubeChapter>();
            try
            {
                using var document = JsonDocument.Parse(json);
                if (document.RootElement.ValueKind == JsonValueKind.Array)
                {
                    foreach (var entry in document.RootElement.EnumerateArray())
                    {
                        if (Json.String(entry, "title") is { Length: > 0 } title && Number(entry, "startSeconds") is { } start)
                        {
                            parsed.Add(new YouTubeChapter(title, start));
                        }
                    }
                }
            }
            catch
            {
            }
            if (parsed.Count > 0)
            {
                chaptersLoaded = true;
                Chapters = parsed;
                Changed?.Invoke();
                return;
            }
            if (++chapterRetries > 3) return;
            await Task.Delay(1500);
        }
    }

    void Run(string script)
    {
        if (WebView?.CoreWebView2 is { } core) _ = core.ExecuteScriptAsync(script);
    }


    public void TogglePlayPause() => Run("""
        (async function() {
            var video = window.__yt.getPlaybackVideo();
            if (!video) { return; }
            var mediaMissing = (window.__yt && window.__yt.mediaMissing)
                ? window.__yt.mediaMissing(video)
                : (video.readyState === 0 && !video.currentSrc && !video.srcObject);
            if (video.paused || (mediaMissing && !window.__yt.isInPiP())) {
                window.__yt.autoplayBlocked = false;
                window.__yt.userPaused = false;
                window.__yt.exitedPiPRecently = false;
                if (!video.paused) { window.__yt.pauseVideo(video); }
                try { await window.__yt.resumeVideo(video); } catch (error) {}
                return;
            }
            window.__yt.userPaused = true;
            window.__yt.pauseVideo(video);
        })();
        """);

    public void Pause() => Run("""
        (function() {
            var video = window.__yt.getPlaybackVideo();
            if (!video) { return; }
            window.__yt.userPaused = true;
            window.__yt.pauseVideo(video);
        })();
        """);

    public void Seek(double time) =>
        Run($"(function(){{var video=document.querySelector('video');if(video){{video.currentTime={time.ToString(CultureInfo.InvariantCulture)};}}}})();");

    public void SeekBy(double offset)
    {
        var value = offset.ToString(CultureInfo.InvariantCulture);
        Run($$"""
            (function() {
                var video = window.__yt ? window.__yt.getPlaybackVideo() : document.querySelector('video');
                if (!video) { return; }
                var end = isFinite(video.duration) ? video.duration : video.currentTime + {{value}};
                video.currentTime = Math.min(Math.max(video.currentTime + {{value}}, 0), end);
            })();
            """);
    }

    public void SkipAd()
    {
        if (player.ValueKind == JsonValueKind.Object) Run(player.GetProperty("skipAd").GetString() ?? "");
    }

    // Moved to another parent, WinUI's WebView2 stops showing the video until it's hidden and shown again.
    public static void PrepareToMove(WebView2 webView)
    {
        webView.Loaded -= Reshow;
        webView.Loaded += Reshow;
    }

    static void Reshow(object sender, RoutedEventArgs e)
    {
        var webView = (WebView2)sender;
        webView.Loaded -= Reshow;
        if (webView.CoreWebView2 == null) return;
        webView.Visibility = Visibility.Collapsed;
        // After the old parent's Unloaded, which WinUI can deliver after the new Loaded.
        var timer = webView.DispatcherQueue.CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(150);
        timer.IsRepeating = false;
        timer.Tick += (_, _) => webView.Visibility = Visibility.Visible;
        timer.Start();
    }

    public void SetVideoOnlyLayout(bool isEnabled) => Run($$"""
        (function() {
            if (!document.getElementById('sakura-pip-style')) {
                var style = document.createElement('style');
                style.id = 'sakura-pip-style';
                style.textContent = 'html.sakura-pip video {'
                    + ' position: fixed !important; left: 0 !important; top: 0 !important;'
                    + ' right: auto !important; bottom: auto !important;'
                    + ' width: 100vw !important; height: 100vh !important;'
                    + ' max-width: none !important; max-height: none !important;'
                    + ' margin: 0 !important; transform: none !important;'
                    + ' object-fit: contain !important; background: black !important;'
                    + ' z-index: 2147483646 !important; }'
                    + ' html.sakura-pip *:has(video) { transform: none !important; filter: none !important;'
                    + ' contain: none !important; perspective: none !important; will-change: auto !important; }'
                    + ' html.sakura-pip, html.sakura-pip body {'
                    + ' background: black !important; overflow: hidden !important; }';
                document.head.appendChild(style);
            }
            document.documentElement.classList.toggle('sakura-pip', {{(isEnabled ? "true" : "false")}});
            document.querySelectorAll('video').forEach(function(video) { video.controls = false; });
        })();
        """);

    void RememberPlaybackPosition()
    {
        if (Article == null || CurrentTime <= 0 || engine == null) return;
        _ = engine.Call("saveYouTubePosition", new JsonObject { ["url"] = Article.Url, ["position"] = CurrentTime, ["duration"] = Duration });
    }

    public void Stop()
    {
        TearDown();
        Article = null;
    }

    void TearDown()
    {
        if (PictureInPicture.Shared.IsActive) PictureInPicture.Shared.Exit(this, returningToContent: false);
        RememberPlaybackPosition();
        kickTimer?.Stop();
        if (WebView is { } webView)
        {
            if (webView.Parent is Panel parent) parent.Children.Remove(webView);
            webView.Close();
        }
        WebView = null;
        IsPlaying = IsAd = IsAdSkippable = IsPagePiP = IsReady = false;
        CurrentTime = Duration = 0;
        AspectRatio = 16.0 / 9;
        Chapters = [];
        Description = null;
        chaptersLoaded = false;
        chapterRetries = 0;
        player = default;
        Changed?.Invoke();
    }

    public static string FormatTime(double seconds)
    {
        if (double.IsNaN(seconds) || seconds < 0) seconds = 0;
        var time = TimeSpan.FromSeconds(Math.Floor(seconds));
        return time.TotalHours >= 1 ? time.ToString(@"h\:mm\:ss") : time.ToString(@"m\:ss");
    }
}
