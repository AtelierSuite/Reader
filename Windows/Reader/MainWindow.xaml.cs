using System.Collections.ObjectModel;
using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Reader.Engine;
using Windows.ApplicationModel.DataTransfer;
using Windows.Storage.Pickers;
using Windows.System;

namespace Reader;

public sealed partial class MainWindow : Window
{
    readonly EngineClient engine;
    readonly ObservableCollection<SidebarItem> sidebarItems = new();
    readonly ObservableCollection<ContentItem> contentItems = new();
    Dictionary<long, Feed> feeds = new();
    JsonElement lists;
    string location = "today";
    string pageTitle = "";
    ContentItem? openItem;
    bool restoringSelection;
    bool unreadOnly;
    bool? pageHidesRead;
    HashSet<long>? shownIds;
    string style = "inbox";
    JsonElement? styleSections;
    bool reloadPending;
    bool refreshing;
    JsonElement settings;
    Microsoft.UI.Dispatching.DispatcherQueueTimer? refreshTimer;
    int listGeneration;
    int readerGeneration;

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern uint GetDpiForWindow(IntPtr window);

    public MainWindow(string? openPath = null)
    {
        InitializeComponent();
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(DragRegion);
        AppWindow.TitleBar.PreferredHeightOption = Microsoft.UI.Windowing.TitleBarHeightOption.Tall;
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "Reader.ico"));
        var scale = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0;
        AppWindow.Resize(new Windows.Graphics.SizeInt32((int)(1280 * scale), (int)(820 * scale)));
        Title = "Reader";
        TitleText.Text = "Reader";

        engine = new EngineClient(DispatcherQueue);
        engine.Changed += () => _ = ReloadAfterChange();
        engine.RefreshProgress += ShowRefreshProgress;

        Sidebar.ItemsSource = sidebarItems;
        TrackSidebarExpansion();
        Sidebar.SelectionChanged += (_, e) =>
        {
            if (e.AddedItems.FirstOrDefault() is SidebarItem { IsGroup: false } item) Navigate(item);
        };
        ContentList.ItemsSource = contentItems;
        ContentList.SelectionChanged += (_, _) =>
        {
            if (!restoringSelection && ContentList.SelectedItem is ContentItem item) _ = Open(item);
        };
        ContentList.ContextRequested += OnContentContextRequested;
        ContentGrid.ItemsSource = contentItems;
        ContentGrid.SelectionChanged += (_, _) =>
        {
            if (ContentGrid.SelectedItem is ContentItem item) OpenFromGrid(item);
        };
        ContentGrid.ContextRequested += OnContentContextRequested;
        ContentGrid.SizeChanged += (_, _) => { LayOutTiles(); HookScrolling(); };
        ContentGrid.Loaded += (_, _) => { LayOutTiles(); HookScrolling(); };
        ContentList.Loaded += (_, _) => HookScrolling();
        SearchBox.PlaceholderText = Loc.T("Search", "Tab.Search");
        SearchBox.QuerySubmitted += (_, e) => Search(e.QueryText);
        Sidebar.ContextRequested += OnSidebarContextRequested;
        TodayPane.OpenArticle += OpenFromGrid;
        TodayPane.OpenLocation += SelectAndNavigate;
        TodayPane.ArticleContextRequested += OnContentContextRequested;
        YouTubeSession.Shared.ShowArticleRequested += ShowArticleFromPlayer;
        PodcastPlayer.Shared.ShowArticleRequested += ShowArticleFromPlayer;
        PodcastPlayer.Shared.Configure(engine, DispatcherQueue);
        Closed += (_, _) =>
        {
            PodcastPlayer.Shared.Stop();
            YouTubeSession.Shared.Stop();
            PictureInPicture.Shared.Shutdown();
        };

        TitleBarArea.SizeChanged += (_, _) => PlaceTitle();
        TitleStack.SizeChanged += (_, _) => PlaceTitle();
        NowPlaying.SizeChanged += (_, _) => PlaceTitle();
        BuildMenus();
        LabelToolbar();
        SetUpBookmarkBar();
        SetUpShortcuts();
        SetUpPageNavigation();
        SetUpBackground();
        SetUpNotifications();
        _ = Start(openPath);
    }

    async Task Start(string? openPath)
    {
        var strings = new JsonObject();
        foreach (var (key, value) in Loc.Table) strings[key] = value;
        var result = await engine.Call("init", new JsonObject { ["strings"] = strings, ["locale"] = CultureInfo.CurrentCulture.Name });
        if (!result.Ok)
        {
            await ShowMessage(result.Error ?? "");
            return;
        }
        await LoadSidebar();
        SelectLocation(location);
        await LoadContent();
        await LoadSettings();
        await ShowWelcomeIfNeeded();
        await ScheduleNotificationChecks();
        await DidStart();
        if (openPath != null && File.Exists(openPath)) await ImportOPML(openPath);
        else if (Setting("App.FetchOnStartup", true)) await Refresh("allContent");
        if (Setting("Cleanup.Automatic.Enabled", false))
        {
            var cutoff = settings.TryGetProperty("Cleanup.Automatic.Cutoff", out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : "last30Days";
            await engine.Job("cleanup", new JsonObject { ["cutoff"] = cutoff, ["includeBookmarks"] = Setting("Cleanup.Automatic.IncludeBookmarks", false) });
            await LoadSidebar();
            await LoadContent(keepSelection: true);
        }
    }

    async Task ShowWelcomeIfNeeded()
    {
        var seen = await engine.Call("defaults", new JsonObject { ["keys"] = new JsonArray(WelcomeDialog.CompletedKey) });
        if (!seen.Ok || seen.Result.TryGetProperty(WelcomeDialog.CompletedKey, out var value)
            && (value.ValueKind == JsonValueKind.True || value.ValueKind == JsonValueKind.Number && value.GetInt32() != 0)) return;
        await Present(new WelcomeDialog());
        await engine.Call("setDefault", new JsonObject { ["key"] = WelcomeDialog.CompletedKey, ["value"] = true });
    }

    readonly HashSet<string> iconLookups = new();

    async Task LookUpIcons()
    {
        var pending = feeds.Values.Where(feed => feed.NeedsIconLookup && feed.IconKey.Length > 0 && iconLookups.Add(feed.IconKey)).ToList();
        if (pending.Count == 0) return;
        using var slots = new SemaphoreSlim(6);
        var results = await Task.WhenAll(pending.Select(async feed =>
        {
            await slots.WaitAsync();
            try { return await engine.Job("resolveIcon", new JsonObject { ["id"] = feed.Id }); }
            finally { slots.Release(); }
        }));
        if (results.Any(result => result.Ok && result.Result.ValueKind == JsonValueKind.String)) await LoadSidebar();
    }

    // MARK: - Settings

    async Task LoadSettings()
    {
        var result = await engine.Call("defaults", new JsonObject { ["keys"] = new JsonArray(SettingsDialog.Keys.Select(k => (JsonNode)k!).ToArray()) });
        if (result.Ok) settings = result.Result.Clone();
        UpdateTaskbarBadge();
        refreshTimer ??= DispatcherQueue.CreateTimer();
        refreshTimer.Stop();
        if (!Setting("BackgroundRefresh.Enabled", true)) return;
        var minutes = settings.TryGetProperty("BackgroundRefresh.Interval", out var interval) && interval.ValueKind == JsonValueKind.Number ? interval.GetInt32() : 240;
        refreshTimer.Interval = TimeSpan.FromMinutes(Math.Max(15, minutes));
        refreshTimer.Tick -= OnRefreshTimer;
        refreshTimer.Tick += OnRefreshTimer;
        refreshTimer.Start();
    }

    async void OnRefreshTimer(Microsoft.UI.Dispatching.DispatcherQueueTimer sender, object args) => await Refresh("allContent");

    bool Setting(string key, bool fallback)
    {
        if (settings.ValueKind != JsonValueKind.Object || !settings.TryGetProperty(key, out var value)) return fallback;
        return value.ValueKind switch { JsonValueKind.True => true, JsonValueKind.False => false, JsonValueKind.Number => value.GetInt32() != 0, _ => fallback };
    }

    bool OpensInBrowser(Feed? feed) =>
        (feed?.OpenMode ?? (settings.ValueKind == JsonValueKind.Object && settings.TryGetProperty("Reading.LinkOpenMode", out var mode) && mode.ValueKind == JsonValueKind.String ? mode.GetString() : null)) == "browser";

    int totalUnread;

    void UpdateTaskbarBadge()
    {
        var shows = settings.ValueKind == JsonValueKind.Object && settings.TryGetProperty("Display.UnreadBadgeMode", out var mode)
            && mode.ValueKind == JsonValueKind.String && mode.GetString() == "homeScreenOnly";
        TaskbarBadge.Show(WinRT.Interop.WindowNative.GetWindowHandle(this), shows ? totalUnread : 0);
    }

    bool IsExcludedSite(string url) =>
        ExcludedSites.Contains(ExcludedSites.Domains(settings.ValueKind == JsonValueKind.Object && settings.TryGetProperty(ExcludedSites.StorageKey, out var stored) ? stored : default), url);

    async Task OpenSettings()
    {
        var dialog = new SettingsDialog(engine, PickOPML, ExportOPML, DescribeLocation)
        {
            XamlRoot = Root.XamlRoot,
            RequestedTheme = Root.ActualTheme,
            Feeds = feeds.Values.ToList(),
        };
        await Present(dialog);
        if (!dialog.Changed) return;
        await LoadSettings();
        await ScheduleNotificationChecks();
        await LoadSidebar();
        await LoadContent(keepSelection: true);
    }

    // MARK: - Sidebar

    async Task LoadSidebar()
    {
        var result = await engine.Call("sidebar");
        if (!result.Ok) return;
        var root = result.Result;
        feeds = root.GetProperty("feeds").EnumerateArray().Select(Feed.Parse).ToDictionary(feed => feed.Id);
        _ = LookUpIcons();

        var items = new List<SidebarItem>
        {
            new() { Location = "today", Title = Loc.T("Browser", "StartPage.Title"), Glyph = Icons.ListGlyph("newspaper") },
            new() { Location = "allContent", Title = Loc.T("Browser", "Location.AllContent"), Glyph = "", Unread = root.GetProperty("unread").GetInt32() },
            new() { Location = "bookmarks", Title = Loc.T("Browser", "Location.Bookmarks"), Glyph = "" },
        };
        quickAccessOrder = root.GetProperty("quickAccess").EnumerateArray()
            .Select(entry => (Location: entry.GetProperty("location").GetString()!, Hidden: entry.GetProperty("hidden").GetBoolean())).ToList();
        var hiddenLocations = quickAccessOrder.Where(entry => entry.Hidden).Select(entry => entry.Location).ToHashSet();
        totalUnread = root.GetProperty("unread").GetInt32();
        UpdateTaskbarBadge();
        var bookmarksNode = items[2];
        var bookmarkData = root.GetProperty("bookmarks");
        foreach (var folder in bookmarkData.GetProperty("folders").EnumerateArray())
        {
            var id = folder.GetProperty("id").GetInt64();
            var icon = folder.GetProperty("icon").GetString() ?? "";
            bookmarksNode.Children.Add(new SidebarItem
            {
                Location = $"bookmarkFolder:{id}",
                Title = folder.GetProperty("name").GetString() ?? "",
                Glyph = Icons.ListGlyph(icon),
                FolderId = id,
                FolderIcon = icon,
                Unread = folder.GetProperty("count").GetInt32(),
            });
        }
        foreach (var tag in bookmarkData.GetProperty("tags").EnumerateArray())
        {
            var id = tag.GetProperty("id").GetInt64();
            bookmarksNode.Children.Add(new SidebarItem
            {
                Location = $"bookmarkTag:{id}",
                Title = tag.GetProperty("name").GetString() ?? "",
                Glyph = "\uE8EC",
                TagId = id,
                Unread = tag.GetProperty("count").GetInt32(),
            });
        }
        bookmarksNode.IsExpanded = IsSidebarExpanded("bookmarks", true);
        items.RemoveAll(item => hiddenLocations.Contains(item.Location));
        lists = root.GetProperty("lists").Clone();
        var visibleLists = lists.EnumerateArray().Where(list => !hiddenLocations.Contains($"list:{list.GetProperty("id").GetInt64()}"))
            .OrderBy(list => QuickAccessIndex($"list:{list.GetProperty("id").GetInt64()}")).ToList();
        if (visibleLists.Count > 0)
        {
            var group = new SidebarItem { Location = "group:lists", Title = Loc.T("Tabs.Lists"), IsGroup = true, IsExpanded = IsSidebarExpanded("group:lists", true) };
            foreach (var list in visibleLists)
            {
                var feedIds = list.GetProperty("feedIDs").EnumerateArray().Select(id => id.GetInt64()).ToArray();
                var icon = list.GetProperty("icon").GetString() ?? "";
                group.Children.Add(new SidebarItem
                {
                    Location = $"list:{list.GetProperty("id").GetInt64()}",
                    Title = list.GetProperty("name").GetString() ?? "",
                    ListId = list.GetProperty("id").GetInt64(),
                    ListIcon = icon,
                    ListFeedIds = feedIds,
                    Glyph = Icons.ListGlyph(icon),
                    Unread = feedIds.Sum(id => feeds.TryGetValue(id, out var feed) && !feed.Muted ? feed.Unread : 0),
                });
            }
            items.Add(group);
        }
        var sections = root.GetProperty("sections").EnumerateArray().Select(section => section.GetString()!)
            .Where(section => !hiddenLocations.Contains($"section:{section}")).ToList();
        if (sections.Count > 0)
        {
            var following = new SidebarItem { Location = "group:following", Title = Loc.T("Feeds", "Sidebar.Following"), IsGroup = true, IsExpanded = IsSidebarExpanded("group:following", true) };
            foreach (var section in sections.OrderBy(section => QuickAccessIndex($"section:{section}")))
            {
                var sectionFeeds = feeds.Values.Where(feed => feed.Section == section)
                    .OrderBy(feed => feed.Title, StringComparer.CurrentCultureIgnoreCase).ToList();
                var node = new SidebarItem
                {
                    Location = $"section:{section}",
                    Title = SectionTitle(section),
                    Glyph = SectionGlyph(section),
                    Section = section,
                    Unread = sectionFeeds.Where(feed => !feed.Muted).Sum(feed => feed.Unread),
                    IsExpanded = IsSidebarExpanded($"section:{section}", sectionFeeds.Count <= 30),
                };
                foreach (var feed in sectionFeeds)
                {
                    node.Children.Add(new SidebarItem
                    {
                        Location = $"feed:{feed.Id}",
                        Title = feed.Title,
                        Icon = FeedIcons.For(feed),
                        Glyph = "",
                        Unread = feed.Muted ? 0 : feed.Unread,
                        Feed = feed,
                    });
                }
                following.Children.Add(node);
            }
            items.Add(following);
        }
        if (SameSidebarShape(sidebarItems, items))
        {
            UpdateSidebarInPlace(sidebarItems, items);
            return;
        }
        rebuildingSidebar = true;
        sidebarItems.Clear();
        foreach (var item in items) sidebarItems.Add(item);
        SelectLocation(location);
        var generation = ++sidebarGeneration;
        DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () => ApplySidebarExpansion(items, generation));
    }

    // Rebuilding the TreeView loses its expansion state, so count-only changes such as marking read update in place.
    static bool SameSidebarShape(IList<SidebarItem> current, IList<SidebarItem> next) =>
        current.Count == next.Count && current.Zip(next).All(pair =>
            pair.First.Location == pair.Second.Location && pair.First.Title == pair.Second.Title &&
            pair.First.Glyph == pair.Second.Glyph && pair.First.Section == pair.Second.Section &&
            ReferenceEquals(pair.First.Icon, pair.Second.Icon) &&
            SameSidebarShape(pair.First.Children, pair.Second.Children));

    static void UpdateSidebarInPlace(IList<SidebarItem> current, IList<SidebarItem> next)
    {
        foreach (var (item, fresh) in current.Zip(next))
        {
            item.Unread = fresh.Unread;
            item.Feed = fresh.Feed;
            item.ListIcon = fresh.ListIcon;
            item.ListFeedIds = fresh.ListFeedIds;
            item.FolderIcon = fresh.FolderIcon;
            UpdateSidebarInPlace(item.Children, fresh.Children);
        }
    }

    readonly Dictionary<string, bool> sidebarExpansion = new();
    bool rebuildingSidebar;

    int sidebarGeneration;

    void ApplySidebarExpansion(List<SidebarItem> level, int generation)
    {
        if (generation != sidebarGeneration) return;
        var next = new List<SidebarItem>();
        foreach (var item in level.Where(item => item.Children.Count > 0))
        {
            if (Sidebar.ContainerFromItem(item) is TreeViewItem container && container.IsExpanded != item.IsExpanded)
            {
                container.IsExpanded = item.IsExpanded;
            }
            if (item.IsExpanded) next.AddRange(item.Children);
        }
        if (next.Count > 0)
        {
            DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () => ApplySidebarExpansion(next, generation));
        }
        else
        {
            rebuildingSidebar = false;
        }
    }

    bool IsSidebarExpanded(string location, bool fallback) => sidebarExpansion.TryGetValue(location, out var expanded) ? expanded : fallback;

    void TrackSidebarExpansion()
    {
        Sidebar.Expanding += (_, e) =>
        {
            if (!rebuildingSidebar && e.Item is SidebarItem item) sidebarExpansion[item.Location] = item.IsExpanded = true;
        };
        Sidebar.Collapsed += (_, e) =>
        {
            if (!rebuildingSidebar && e.Item is SidebarItem item) sidebarExpansion[item.Location] = item.IsExpanded = false;
        };
    }

    List<(string Location, bool Hidden)> quickAccessOrder = [];

    int QuickAccessIndex(string target)
    {
        var index = quickAccessOrder.FindIndex(entry => entry.Location == target);
        return index < 0 ? int.MaxValue : index;
    }

    static string SectionTitle(string section)
    {
        var name = section switch
        {
            "appStore" => "AppStore",
            "playStore" => "PlayStore",
            "hackerNews" => "HackerNews",
            "x" => "X",
            "youtube" => "YouTube",
            "dlsite" => "DLsite",
            "dmm" => "DMM",
            "github" => "GitHub",
            _ => char.ToUpperInvariant(section[0]) + section[1..],
        };
        return Loc.T("Feeds", $"FeedSection.{name}");
    }

    (string Title, string Glyph) DescribeLocation(string target)
    {
        if (target == "allContent") return (Loc.T("Browser", "Location.AllContent"), "\uE80F");
        if (target == "bookmarks") return (Loc.T("Browser", "Location.Bookmarks"), "\uE8A4");
        if (target.StartsWith("section:")) return (SectionTitle(target[8..]), SectionGlyph(target[8..]));
        if (target.StartsWith("list:") && lists.ValueKind == JsonValueKind.Array)
        {
            foreach (var list in lists.EnumerateArray())
            {
                if ($"list:{list.GetProperty("id").GetInt64()}" != target) continue;
                return (list.GetProperty("name").GetString() ?? "", Icons.ListGlyph(list.GetProperty("icon").GetString()));
            }
        }
        return (target, "\uE8FD");
    }

    static string SectionGlyph(string section) => section switch
    {
        "feeds" => "",
        "podcasts" => "",
        "mail" => "\uE715",
        "youtube" or "vimeo" or "niconico" or "netflix" => "",
        "appStore" or "playStore" => "",
        "github" => "",
        _ => "",
    };

    SidebarItem? pendingSidebarSelection;

    void SelectLocation(string target)
    {
        foreach (var item in sidebarItems.SelectMany(item => item.Children.SelectMany(child => child.Children.Prepend(child)).Prepend(item)))
        {
            if (item.Location != target) continue;
            SelectSidebarItem(item);
            pageTitle = item.Title;
            PageTitle.Text = item.Title;
            return;
        }
    }

    // TreeView faults natively when SelectedItem names an item whose container isn't realized yet.
    void SelectSidebarItem(SidebarItem item)
    {
        pendingSidebarSelection = item;
        if (TrySelectPending()) return;
        Sidebar.LayoutUpdated -= OnSidebarLayoutUpdated;
        Sidebar.LayoutUpdated += OnSidebarLayoutUpdated;
    }

    void OnSidebarLayoutUpdated(object? sender, object e)
    {
        if (TrySelectPending()) Sidebar.LayoutUpdated -= OnSidebarLayoutUpdated;
    }

    bool TrySelectPending()
    {
        if (pendingSidebarSelection is not { } item) return true;
        if (Sidebar.ContainerFromItem(item) == null) return false;
        pendingSidebarSelection = null;
        if (Sidebar.SelectedItem != item) Sidebar.SelectedItem = item;
        return true;
    }

    void Navigate(SidebarItem item)
    {
        if (item.Location == location && contentItems.Count > 0) return;
        if (ReaderBackButton.Visibility == Visibility.Visible) CloseGridReader();
        location = item.Location;
        pageTitle = item.Title;
        PageTitle.Text = item.Title;
        _ = LoadContent();
    }

    void Search(string query)
    {
        query = query.Trim();
        if (query.Length == 0) return;
        if (ReaderBackButton.Visibility == Visibility.Visible) CloseGridReader();
        location = $"search:{query}";
        pageTitle = query;
        PageTitle.Text = query;
        Sidebar.SelectedItem = null;
        _ = LoadContent();
    }

    void UpdateFeedErrorBar()
    {
        if (location.StartsWith("feed:", StringComparison.Ordinal)
            && long.TryParse(location[5..], out var feedId)
            && feeds.TryGetValue(feedId, out var feed)
            && !string.IsNullOrEmpty(feed.RefreshError))
        {
            FeedErrorBar.Message = feed.RefreshError;
            FeedErrorBar.IsOpen = true;
        }
        else
        {
            FeedErrorBar.IsOpen = false;
            FeedErrorBar.Message = "";
        }
    }

    // MARK: - Content list

    async Task LoadContent(bool keepSelection = false)
    {
        var generation = ++listGeneration;
        if (location == "today")
        {
            await ShowToday(generation);
            return;
        }
        TodayPane.Visibility = Visibility.Collapsed;
        ListPane.Visibility = Visibility.Visible;
        LoadingBar.Visibility = keepSelection ? Visibility.Collapsed : Visibility.Visible;
        ShowBookmarkBar(IsBookmarksPage(location));
        UpdateFeedErrorBar();
        var request = new JsonObject { ["location"] = location };
        AddBookmarkOptions(request);
        var result = await engine.Job("articles", request);
        if (generation != listGeneration) return;
        LoadingBar.Visibility = Visibility.Collapsed;
        if (!result.Ok) return;
        var selectedId = keepSelection ? openItem?.Id : null;
        var page = result.Result.GetProperty("page");
        var loaded = result.Result.GetProperty("articles").EnumerateArray().Select(e => ContentItem.Parse(e, feeds)).ToList();
        UpdateMarkAllRead(page.GetProperty("canMarkAllRead").GetBoolean());
        bookmarkSort = page.GetProperty("bookmarkSort").GetString() ?? "newest";
        var stored = page.GetProperty("hidesRead");
        pageHidesRead = stored.ValueKind == JsonValueKind.Null ? null : stored.GetBoolean();
        var hides = !Doomscrolling && (pageHidesRead ?? unreadOnly);
        UnreadButton.IsChecked = hides;
        UnreadButton.IsEnabled = !Doomscrolling;
        if (hideReadMenuItem != null) hideReadMenuItem.IsEnabled = !Doomscrolling;
        // As on the Mac, hiding read content keeps what was unread when the page opened.
        if (!hides) shownIds = null;
        else if (!keepSelection || shownIds == null) shownIds = loaded.Where(item => !item.Read).Select(item => item.Id).ToHashSet();
        else shownIds.UnionWith(loaded.Where(item => !item.Read).Select(item => item.Id));
        var visible = shownIds == null ? loaded : loaded.Where(item => shownIds.Contains(item.Id)).ToList();
        if (!keepSelection) BeginBatches(visible);
        var items = PresentBatches(visible);
        styleSections = page.GetProperty("styles").Clone();
        ApplyStyle(page.GetProperty("style").GetString() ?? "inbox", items);
        if (keepSelection && items.Select(item => item.Id).SequenceEqual(contentItems.Select(item => item.Id)))
        {
            foreach (var (current, fresh) in contentItems.Zip(items)) current.Read = fresh.Read;
        }
        else
        {
            contentItems.Clear();
            foreach (var item in items) contentItems.Add(item);
            if (selectedId is { } id && contentItems.FirstOrDefault(item => item.Id == id) is { } selected)
            {
                restoringSelection = true;
                try
                {
                    ContentList.SelectedItem = selected;
                    openItem = selected;
                    UpdateReaderToolbar();
                }
                finally
                {
                    restoringSelection = false;
                }
            }
        }
        EmptyState.Visibility = contentItems.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        EmptyText.Text = Loc.T("Articles", "Empty.Title");
        HookScrolling();
        TitleText.Text = pageTitle;
        SubtitleText.Text = "";
    }

    async Task ReloadAfterChange()
    {
        if (reloadPending) return;
        reloadPending = true;
        await Task.Delay(250);
        reloadPending = false;
        await LoadSidebar();
        await LoadContent(keepSelection: true);
    }

    // MARK: - Reader

    async Task Open(ContentItem item, bool returning = false)
    {
        if (OpensInBrowser(feeds.GetValueOrDefault(item.FeedId)) || IsExcludedSite(item.Url))
        {
            OpenLink(item.Url);
            if (!item.Read)
            {
                item.Read = true;
                _ = engine.Call("markRead", new JsonObject { ["id"] = item.Id, ["read"] = true });
            }
            return;
        }
        var generation = ++readerGeneration;
        openItem = item;
        if (!returning) ResetPageHistory();
        ReaderEmpty.Visibility = Visibility.Collapsed;
        ReaderToolbar.Visibility = Visibility.Visible;
        UpdateReaderToolbar();
        if (item.IsYouTube)
        {
            ShowYouTube(item);
            return;
        }
        if (item.AudioUrl != null)
        {
            ShowPodcast(item);
            return;
        }
        RemovePlayerView();
        ReaderContent.Children.Clear();
        ReaderContent.Children.Add(Header(item));
        var loading = new ProgressRing { IsActive = true, Width = 24, Height = 24, Margin = new Thickness(0, 24, 0, 0) };
        ReaderContent.Children.Add(loading);
        ReaderScroll.ChangeView(null, 0, null, true);

        if (!item.Read)
        {
            item.Read = true;
            _ = engine.Call("markRead", new JsonObject { ["id"] = item.Id, ["read"] = true });
            UpdateReaderToolbar();
        }

        var result = await engine.Job("content", new JsonObject { ["id"] = item.Id });
        if (generation != readerGeneration) return;
        ReaderContent.Children.Remove(loading);
        if (!result.Ok)
        {
            ReaderContent.Children.Add(new TextBlock { Text = result.Error, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
            return;
        }
        var blocks = ContentRenderer.Blocks(result.Result.GetProperty("blocks"), OpenContentLink).ToList();
        if (blocks.Count == 0) blocks.Add(ContentRenderer.LinkCard("\uE774", Loc.T("Articles", "Article.OpenInBrowser"), item.Url, OpenLink));
        foreach (var element in blocks) ReaderContent.Children.Add(element);
    }

    // MARK: - YouTube

    YouTubePlayerView? youTubeView;
    Grid? fullScreenHost;
    KeyboardAccelerator? fullScreenEscape;

    void ShowYouTube(ContentItem item)
    {
        RemovePlayerView();
        if (!item.Read)
        {
            item.Read = true;
            _ = engine.Call("markRead", new JsonObject { ["id"] = item.Id, ["read"] = true });
            UpdateReaderToolbar();
        }
        ReaderScroll.Visibility = Visibility.Collapsed;
        youTubeView = new YouTubePlayerView(item, engine);
        youTubeView.OpenLink += OpenLink;
        youTubeView.FullScreenRequested += EnterVideoFullScreen;
        Grid.SetRow(youTubeView, 1);
        ReaderPane.Children.Add(youTubeView);
    }

    void RemovePlayerView()
    {
        if (podcastView != null)
        {
            ReaderPane.Children.Remove(podcastView);
            podcastView = null;
        }
        if (youTubeView != null)
        {
            ReaderPane.Children.Remove(youTubeView);
            youTubeView = null;
        }
        ReaderScroll.Visibility = Visibility.Visible;
    }

    // MARK: - Podcasts

    PodcastPlayerView? podcastView;

    void ShowPodcast(ContentItem item)
    {
        RemovePlayerView();
        if (!item.Read)
        {
            item.Read = true;
            _ = engine.Call("markRead", new JsonObject { ["id"] = item.Id, ["read"] = true });
            UpdateReaderToolbar();
        }
        ReaderScroll.Visibility = Visibility.Collapsed;
        podcastView = new PodcastPlayerView(item, engine);
        podcastView.OpenLink += OpenLink;
        Grid.SetRow(podcastView, 1);
        ReaderPane.Children.Add(podcastView);
    }

    void ShowArticleFromPlayer(ContentItem item)
    {
        Activate();
        if (ReaderPane.Visibility == Visibility.Visible && ReaderBackButton.Visibility == Visibility.Collapsed && TodayPane.Visibility == Visibility.Collapsed)
        {
            _ = Open(item);
        }
        else
        {
            OpenFromGrid(item);
        }
    }

    /// WebView2 won't take a video fullscreen without the page's own click, so the window goes
    /// fullscreen around the web view instead.
    void EnterVideoFullScreen()
    {
        var session = YouTubeSession.Shared;
        if (fullScreenHost != null || session.WebView is not { } webView) return;
        session.SetVideoOnlyLayout(true);
        (webView.Parent as Panel)?.Children.Remove(webView);
        fullScreenHost = new Grid { Background = new SolidColorBrush(Microsoft.UI.Colors.Black) };
        Grid.SetRowSpan(fullScreenHost, 99);
        Grid.SetColumnSpan(fullScreenHost, 99);
        Canvas.SetZIndex(fullScreenHost, 100);
        YouTubeSession.PrepareToMove(webView);
        fullScreenHost.Children.Add(webView);
        var hitLayer = new Border { Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
        DispatcherTimerLite? pendingTap = null;
        hitLayer.Tapped += (_, _) =>
        {
            pendingTap?.Cancel();
            pendingTap = new DispatcherTimerLite(DispatcherQueue, TimeSpan.FromMilliseconds(250), session.TogglePlayPause);
        };
        hitLayer.DoubleTapped += (_, _) =>
        {
            pendingTap?.Cancel();
            ExitVideoFullScreen();
        };
        fullScreenHost.Children.Add(hitLayer);
        Root.Children.Add(fullScreenHost);
        fullScreenEscape = new KeyboardAccelerator { Key = VirtualKey.Escape };
        fullScreenEscape.Invoked += (_, e) =>
        {
            e.Handled = true;
            ExitVideoFullScreen();
        };
        Root.KeyboardAccelerators.Add(fullScreenEscape);
        AppWindow.SetPresenter(Microsoft.UI.Windowing.AppWindowPresenterKind.FullScreen);
    }

    void ExitVideoFullScreen()
    {
        if (fullScreenHost == null) return;
        var webView = fullScreenHost.Children.OfType<WebView2>().FirstOrDefault();
        if (webView != null) fullScreenHost.Children.Remove(webView);
        Root.Children.Remove(fullScreenHost);
        fullScreenHost = null;
        if (fullScreenEscape != null) Root.KeyboardAccelerators.Remove(fullScreenEscape);
        fullScreenEscape = null;
        AppWindow.SetPresenter(Microsoft.UI.Windowing.AppWindowPresenterKind.Default);
        if (webView != null)
        {
            if (youTubeView != null) youTubeView.ReturnFromFullScreen(webView);
            else YouTubeSession.Shared.Stop();
        }
        YouTubeSession.Shared.SetVideoOnlyLayout(false);
    }

    UIElement Header(ContentItem item)
    {
        var header = new StackPanel { Spacing = 8, Margin = new Thickness(0, 8, 0, 8) };
        var source = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        source.Children.Add(new Border { Width = 18, Height = 18, CornerRadius = new CornerRadius(4), Child = new Image { Source = item.FeedIcon, Stretch = Stretch.UniformToFill } });
        source.Children.Add(new TextBlock { Text = item.FeedTitle, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"], VerticalAlignment = VerticalAlignment.Center });
        header.Children.Add(source);

        var displayTitle = string.IsNullOrEmpty(item.FilmTitle) ? item.Title : item.FilmTitle;
        var byline = string.Join(" · ", new[] { item.Author, item.EngagementText, item.Published is { } date ? Dates.Long(date) : null }.Where(part => !string.IsNullOrEmpty(part)));

        if (item.PortraitPoster && !string.IsNullOrEmpty(item.ImageUrl))
        {
            var row = new Grid { ColumnSpacing = 16 };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            var poster = new Border
            {
                Width = 112,
                Height = 168,
                CornerRadius = new CornerRadius(8),
                Background = (Brush)Application.Current.Resources["SubtleFillColorSecondaryBrush"],
                Child = new Image { Source = FeedIcons.Image(item.ImageUrl, 240), Stretch = Stretch.UniformToFill },
            };
            row.Children.Add(poster);
            var details = new StackPanel { Spacing = 6, VerticalAlignment = VerticalAlignment.Top };
            details.Children.Add(new TextBlock { Text = displayTitle, Style = (Style)Application.Current.Resources["TitleTextBlockStyle"], TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true });
            if (!string.IsNullOrEmpty(item.FilmYear))
                details.Children.Add(new TextBlock { Text = item.FilmYear, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
            if (!string.IsNullOrEmpty(item.FilmBadges))
                details.Children.Add(new TextBlock { Text = item.FilmBadges, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
            if (!string.IsNullOrEmpty(item.WatchedDate))
                details.Children.Add(new TextBlock { Text = Loc.T("Articles", "Letterboxd.WatchedOn %@", item.WatchedDate), Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"], Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
            if (byline.Length > 0)
                details.Children.Add(new TextBlock { Text = byline, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"], Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
            Grid.SetColumn(details, 1);
            row.Children.Add(details);
            header.Children.Add(row);
            return header;
        }

        header.Children.Add(new TextBlock { Text = displayTitle, Style = (Style)Application.Current.Resources["TitleTextBlockStyle"], TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true });
        if (byline.Length > 0)
        {
            header.Children.Add(new TextBlock { Text = byline, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"], Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
        }
        return header;
    }

    void UpdateReaderToolbar()
    {
        if (openItem == null) return;
        ReadIcon.Glyph = openItem.Read ? "" : "";
        BookmarkIcon.Glyph = openItem.Bookmarked ? "" : "";
        Label(ReadButton, openItem.Read ? Loc.T("Articles", "Article.MarkUnread") : Loc.T("Articles", "Article.MarkRead"));
        Label(BookmarkButton, openItem.Bookmarked ? Loc.T("Articles", "Article.RemoveBookmark") : Loc.T("Articles", "Article.Bookmark"));
    }

    void OpenLink(string url)
    {
        if (Uri.TryCreate(url, UriKind.Absolute, out var uri)) _ = Launcher.LaunchUriAsync(uri);
    }

    // MARK: - Commands

    void OnToggleSidebar(object sender, RoutedEventArgs e)
    {
        var visible = SidebarPane.Visibility == Visibility.Visible;
        SidebarPane.Visibility = visible ? Visibility.Collapsed : Visibility.Visible;
        SidebarColumn.Width = visible ? new GridLength(0) : new GridLength(264);
        ShowSidebarButton.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
    }

    void OnToggleUnread(object sender, RoutedEventArgs e) => _ = SetHidesRead(UnreadButton.IsChecked == true);

    async Task SetHidesRead(bool hides)
    {
        if (pageHidesRead != null) await engine.Call("setHidesRead", new JsonObject { ["location"] = location, ["value"] = hides });
        else unreadOnly = hides;
        shownIds = null;
        await LoadContent();
    }

    // MARK: - Display styles

    static readonly HashSet<string> listStyles = ["inbox", "compact", "timeline", "feed", "feedSingle", "feedGrid", "feedCompact"];

    bool IsGridStyle => !listStyles.Contains(style);

    void ApplyStyle(string newStyle, List<ContentItem> items)
    {
        var showsText = newStyle != "photos";
        foreach (var item in items) item.TileTextVisibility = showsText ? Visibility.Visible : Visibility.Collapsed;
        if (newStyle != style) contentItems.Clear();
        style = newStyle;
        ContentList.ItemTemplate = (DataTemplate)Root.Resources[style switch
        {
            "compact" => "CompactTemplate",
            "timeline" => "TimelineTemplate",
            "feed" or "feedSingle" or "feedGrid" or "feedCompact" => "PostTemplate",
            _ => "InboxTemplate",
        }];
        ContentList.Visibility = IsGridStyle ? Visibility.Collapsed : Visibility.Visible;
        ContentGrid.Visibility = IsGridStyle ? Visibility.Visible : Visibility.Collapsed;
        Grid.SetColumnSpan(ListPane, IsGridStyle ? 2 : 1);
        if (IsGridStyle)
        {
            if (ReaderBackButton.Visibility != Visibility.Visible) CloseGridReader();
        }
        else
        {
            ReaderBackButton.Visibility = Visibility.Collapsed;
            Grid.SetColumn(ReaderPane, 2);
            Grid.SetColumnSpan(ReaderPane, 1);
            ReaderPane.Background = (Brush)Application.Current.Resources["LayerFillColorDefaultBrush"];
            ReaderPane.Visibility = Visibility.Visible;
        }
        RebuildStyleMenus();
        LayOutTiles(items);
    }

    /// Tiles share the page's width evenly, at a size and shape that depends on the style.
    void LayOutTiles(IEnumerable<ContentItem>? items = null)
    {
        if (!IsGridStyle || ContentGrid.ItemsPanelRoot is not ItemsWrapGrid panel) return;
        var (minimum, ratio) = style switch
        {
            "grid" => (170.0, 0.75),
            "photos" => (190.0, 1.0),
            "video" => (280.0, 0.5625),
            "cards" => (340.0, 0.75),
            "scroll" => (560.0, 0.75),
            "masonry" => (220.0, 1.0),
            _ => (280.0, 0.6),
        };
        var available = ContentGrid.ActualWidth - ContentGrid.Padding.Left - ContentGrid.Padding.Right - 4;
        if (available <= 0) return;
        var columns = Math.Max(1, (int)(available / minimum));
        var width = Math.Floor(available / columns);
        panel.ItemWidth = width;
        var imageHeight = Math.Round((width - 12) * ratio);
        foreach (var item in items ?? contentItems) item.TileImageHeight = imageHeight;
    }

    IEnumerable<MenuFlyoutItemBase> StyleMenuItems(string group)
    {
        if (styleSections is not { } sections) yield break;
        var first = true;
        foreach (var section in sections.EnumerateArray())
        {
            if (!first) yield return new MenuFlyoutSeparator();
            first = false;
            yield return new MenuFlyoutItem { Text = section.GetProperty("title").GetString(), IsEnabled = false };
            foreach (var entry in section.GetProperty("styles").EnumerateArray())
            {
                var id = entry.GetProperty("id").GetString()!;
                var item = new RadioMenuFlyoutItem { Text = entry.GetProperty("name").GetString(), GroupName = group, IsChecked = id == style };
                item.Click += async (_, _) =>
                {
                    await engine.Call("setStyle", new JsonObject { ["location"] = location, ["style"] = id });
                    await LoadContent();
                };
                yield return item;
            }
        }
    }

    MenuFlyoutSubItem? styleSubmenu;
    ToggleMenuFlyoutItem? hideReadMenuItem;
    MenuFlyoutItem? markAllReadMenuItem;
    bool canMarkAllRead = true;

    void UpdateMarkAllRead(bool enabled)
    {
        canMarkAllRead = enabled;
        MarkAllReadButton.IsEnabled = enabled;
        if (markAllReadMenuItem != null) markAllReadMenuItem.IsEnabled = enabled;
    }

    void RebuildStyleMenus()
    {
        var flyout = new MenuFlyout();
        foreach (var item in StyleMenuItems("ToolbarStyle")) flyout.Items.Add(item);
        StyleButton.Flyout = flyout;
        if (styleSubmenu != null)
        {
            styleSubmenu.Items.Clear();
            foreach (var item in StyleMenuItems("MenuStyle")) styleSubmenu.Items.Add(item);
        }
        if (hideReadMenuItem != null) hideReadMenuItem.IsChecked = UnreadButton.IsChecked == true;
    }

    void OpenFromGrid(ContentItem item)
    {
        Grid.SetColumn(ReaderPane, 1);
        Grid.SetColumnSpan(ReaderPane, 2);
        Canvas.SetZIndex(ReaderPane, 1);
        ReaderPane.Background = (Brush)Application.Current.Resources["SolidBackgroundFillColorBaseBrush"];
        ReaderPane.Visibility = Visibility.Visible;
        ReaderBackButton.Visibility = Visibility.Visible;
        _ = Open(item);
    }

    void OnCloseGridReader(object sender, RoutedEventArgs e)
    {
        CloseGridReader();
        ContentGrid.SelectedItem = null;
        if (location == "today") _ = LoadContent();
    }

    void CloseGridReader()
    {
        ReaderPane.Visibility = Visibility.Collapsed;
        ReaderBackButton.Visibility = Visibility.Collapsed;
    }


    async void OnMarkAllRead(object sender, RoutedEventArgs e)
    {
        if (!canMarkAllRead || location == "today") return;
        await engine.Call("markAllRead", new JsonObject { ["location"] = location });
        foreach (var item in contentItems) item.Read = true;
    }

    async void OnRefresh(object sender, RoutedEventArgs e) => await Refresh(LocationForCommands);

    async Task Refresh(string target)
    {
        if (refreshing) return;
        refreshing = true;
        RefreshButton.IsEnabled = false;
        RefreshIcon.Visibility = Visibility.Collapsed;
        RefreshRing.Visibility = Visibility.Visible;
        RefreshRing.IsActive = true;
        RefreshRing.IsIndeterminate = true;
        await engine.Job("refresh", new JsonObject { ["location"] = target });
        refreshing = false;
        RefreshRing.IsActive = false;
        RefreshRing.Visibility = Visibility.Collapsed;
        RefreshIcon.Visibility = Visibility.Visible;
        RefreshButton.IsEnabled = true;
        await LoadSidebar();
        await LoadContent(keepSelection: true);
    }

    void ShowRefreshProgress(int completed, int total, bool loading)
    {
        if (total <= 0 || !RefreshRing.IsActive) return;
        RefreshRing.IsIndeterminate = false;
        RefreshRing.Maximum = total;
        RefreshRing.Value = completed;
    }

    string LocationForCommands => location.StartsWith("group:") || location == "today" ? "allContent" : location;

    async Task ShowToday(int generation)
    {
        UpdateMarkAllRead(false);
        ShowBookmarkBar(false);
        var result = await engine.Job("today");
        if (generation != listGeneration || !result.Ok) return;
        var quickAccess = sidebarItems.SelectMany(item => item.IsGroup ? item.Children.AsEnumerable() : [item])
            .Where(item => item.Location != "today" && !item.Location.StartsWith("group:"))
            .OrderBy(item => QuickAccessIndex(item.Location))
            .Select(item => new TodayView.QuickAccess(item.Location, item.Title, item.Glyph, item.Icon, item.Section));
        TodayPane.Show(result.Result, feeds, quickAccess);
        ListPane.Visibility = Visibility.Collapsed;
        TodayPane.Visibility = Visibility.Visible;
        if (ReaderBackButton.Visibility != Visibility.Visible) CloseGridReader();
        TitleText.Text = pageTitle;
        SubtitleText.Text = "";
    }

    async void OnToggleRead(object sender, RoutedEventArgs e)
    {
        if (openItem == null) return;
        openItem.Read = !openItem.Read;
        UpdateReaderToolbar();
        await engine.Call("markRead", new JsonObject { ["id"] = openItem.Id, ["read"] = openItem.Read });
    }

    async void OnToggleBookmark(object sender, RoutedEventArgs e)
    {
        if (openItem == null) return;
        openItem.Bookmarked = !openItem.Bookmarked;
        UpdateReaderToolbar();
        await engine.Call("toggleBookmark", new JsonObject { ["id"] = openItem.Id });
    }

    void OnCopyLink(object sender, RoutedEventArgs e)
    {
        if (openItem == null) return;
        var package = new DataPackage();
        package.SetText(CurrentReaderUrl);
        Clipboard.SetContent(package);
    }

    void OnOpenInBrowser(object sender, RoutedEventArgs e)
    {
        if (openItem != null) OpenLink(CurrentReaderUrl);
    }

    async void OnAddFeed(object sender, RoutedEventArgs e)
    {
        var dialog = new AddFeedDialog(engine, feeds.Values.Select(feed => feed.Url)) { XamlRoot = Root.XamlRoot, RequestedTheme = Root.ActualTheme };
        await Present(dialog);
        if (dialog.Added) await LoadSidebar();
    }

    async Task PickOPML()
    {
        var picker = new FileOpenPicker();
        WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
        picker.FileTypeFilter.Add(".opml");
        picker.FileTypeFilter.Add(".xml");
        var file = await picker.PickSingleFileAsync();
        if (file != null) await ImportOPML(file.Path);
    }

    async Task ImportOPML(string path)
    {
        var bytes = await File.ReadAllBytesAsync(path);
        var result = await engine.Call("importOPML", null, bytes);
        if (!result.Ok) await ShowMessage(result.Error ?? "");
        await LoadSidebar();
        OnRefresh(this, new RoutedEventArgs());
    }

    async Task ExportOPML()
    {
        var result = await engine.Call("exportOPML");
        if (result.Payload == null) return;
        var picker = new FileSavePicker { SuggestedFileName = "Reader" };
        WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
        picker.FileTypeChoices.Add("OPML", new List<string> { ".opml" });
        var file = await picker.PickSaveFileAsync();
        if (file != null) await File.WriteAllBytesAsync(file.Path, result.Payload);
    }

    async Task Unfollow(Feed feed)
    {
        await engine.Call("deleteFeed", new JsonObject { ["id"] = feed.Id });
        if (location == $"feed:{feed.Id}") location = "allContent";
        await LoadSidebar();
        await LoadContent();
    }

    async Task EditFeed(Feed feed, EditFeedDialog.Tab tab)
    {
        var dialog = new EditFeedDialog(engine, feed.Id, lists, tab) { XamlRoot = Root.XamlRoot, RequestedTheme = Root.ActualTheme };
        await Present(dialog);
        if (!dialog.Changed) return;
        await LoadSidebar();
        await LoadContent(keepSelection: true);
    }

    async Task SetMuted(Feed feed, bool muted)
    {
        await engine.Call("updateFeed", new JsonObject { ["id"] = feed.Id, ["muted"] = muted });
        await LoadSidebar();
    }

    async Task ConfirmUnfollow(Feed feed)
    {
        var dialog = new ContentDialog
        {
            XamlRoot = Root.XamlRoot,
            RequestedTheme = Root.ActualTheme,
            Title = Loc.T("Feeds", "FeedMenu.Unfollow.Title"),
            Content = Loc.T("Feeds", "FeedMenu.Unfollow.Message.%@", feed.Title),
            PrimaryButtonText = Loc.T("Feeds", "FeedMenu.Unfollow.Confirm"),
            CloseButtonText = Loc.T("Shared.Cancel"),
            DefaultButton = ContentDialogButton.Close,
        };
        if (await Present(dialog) == ContentDialogResult.Primary) await Unfollow(feed);
    }

    async Task EditList(SidebarItem? item)
    {
        var dialog = new ListEditDialog(engine, feeds.Values, item?.ListId, item?.Title ?? "", item?.ListIcon, item?.ListFeedIds)
        {
            XamlRoot = Root.XamlRoot,
            RequestedTheme = Root.ActualTheme,
        };
        await Present(dialog);
        if (!dialog.Saved) return;
        await LoadSidebar();
        if (item != null && location == item.Location) await LoadContent(keepSelection: true);
    }

    async Task EditListRules(SidebarItem item)
    {
        if (item.ListId is not { } listId || await ListRulesDialog.Load(engine, listId) is not { } dialog) return;
        await Present(dialog);
        if (dialog.Saved && location == item.Location) await LoadContent(keepSelection: true);
    }

    async Task DeleteList(SidebarItem item)
    {
        var dialog = new ContentDialog
        {
            XamlRoot = Root.XamlRoot,
            RequestedTheme = Root.ActualTheme,
            Title = Loc.T("Lists", "ListMenu.Delete.Title"),
            Content = Loc.T("Lists", "ListMenu.Delete.Message.%@", item.Title),
            PrimaryButtonText = Loc.T("Lists", "ListMenu.Delete.Confirm"),
            CloseButtonText = Loc.T("Shared.Cancel"),
            DefaultButton = ContentDialogButton.Close,
        };
        if (await Present(dialog) != ContentDialogResult.Primary) return;
        await engine.Call("deleteList", new JsonObject { ["id"] = item.ListId });
        if (location == item.Location) location = "allContent";
        await LoadSidebar();
        await LoadContent();
    }

    // MARK: - Menus

    static MenuFlyoutItem Item(string label, Action action, string? glyph = null, VirtualKey? key = null, VirtualKeyModifiers modifiers = VirtualKeyModifiers.Control)
    {
        var item = new MenuFlyoutItem { Text = label };
        if (glyph != null) item.Icon = new FontIcon { Glyph = glyph };
        if (key is { } accelerator) item.KeyboardAccelerators.Add(new KeyboardAccelerator { Key = accelerator, Modifiers = modifiers });
        item.Click += (_, _) => action();
        return item;
    }

    void BuildMenus()
    {
        var file = new MenuBarItem { Title = Loc.T("Mac", "Menu.File") };
        file.Items.Add(Item(Loc.T("Feeds", "AddFeed.Title"), () => OnAddFeed(this, new RoutedEventArgs()), "", VirtualKey.N));
        file.Items.Add(Item(Loc.T("Feeds", "Sidebar.CreateList"), () => _ = EditList(null), "\uE8F4"));
        file.Items.Add(new MenuFlyoutSeparator());
        file.Items.Add(Item(Loc.T("DataManagement", "ImportOPML") + "…", () => _ = PickOPML(), ""));
        file.Items.Add(Item(Loc.T("DataManagement", "ExportOPML") + "…", () => _ = ExportOPML(), ""));
        file.Items.Add(new MenuFlyoutSeparator());
        var settingsItem = Item(Loc.T("Tabs.Settings") + "…", () => _ = OpenSettings(), "\uE713", null);
        settingsItem.KeyboardAcceleratorTextOverride = "Ctrl+,";
        file.Items.Add(settingsItem);
        var settingsKey = new KeyboardAccelerator { Key = (VirtualKey)188, Modifiers = VirtualKeyModifiers.Control };
        settingsKey.Invoked += (sender, e) => { e.Handled = true; _ = OpenSettings(); };
        Root.KeyboardAcceleratorPlacementMode = KeyboardAcceleratorPlacementMode.Hidden;
        Root.KeyboardAccelerators.Add(settingsKey);
        file.Items.Add(new MenuFlyoutSeparator());
        file.Items.Add(Item(Loc.T("Mac", "Menu.Close"), Close, null, VirtualKey.W));
        file.Items.Add(Item(Loc.T("Mac", "Menu.Quit", "Reader"), Quit, null, VirtualKey.Q));

        var edit = new MenuBarItem { Title = Loc.T("Mac", "Menu.Edit") };
        edit.Items.Add(Item(Loc.T("Search", "Tab.Search"), () => SearchBox.Focus(FocusState.Keyboard), "\uE721", VirtualKey.F));
        edit.Items.Add(new MenuFlyoutSeparator());
        edit.Items.Add(Item(Loc.T("Articles", "Article.CopyLink"), () => OnCopyLink(this, new RoutedEventArgs()), ""));

        var view = new MenuBarItem { Title = Loc.T("Mac", "Menu.View") };
        view.Items.Add(Item(Loc.T("Mac", "Menu.ShowSidebar"), () => OnToggleSidebar(this, new RoutedEventArgs()), "", VirtualKey.S, VirtualKeyModifiers.Control | VirtualKeyModifiers.Menu));
        view.Items.Add(new MenuFlyoutSeparator());
        view.Items.Add(Item(Loc.T("Articles", "Scroll.Refresh"), () => OnRefresh(this, new RoutedEventArgs()), "", VirtualKey.R));
        markAllReadMenuItem = Item(Loc.T("Articles", "MarkAllRead"), () => OnMarkAllRead(this, new RoutedEventArgs()), "", VirtualKey.K, VirtualKeyModifiers.Control | VirtualKeyModifiers.Shift);
        view.Items.Add(markAllReadMenuItem);
        hideReadMenuItem = new ToggleMenuFlyoutItem { Text = Loc.T("Articles", "HideReadContent") };
        hideReadMenuItem.Click += (_, _) => _ = SetHidesRead(hideReadMenuItem.IsChecked);
        view.Items.Add(hideReadMenuItem);
        styleSubmenu = new MenuFlyoutSubItem { Text = Loc.T("Articles", "DisplayStyle") };
        view.Items.Add(styleSubmenu);

        var go = new MenuBarItem { Title = Loc.T("Mac", "Menu.Go") };
        go.Items.Add(Item(Loc.T("Browser", "StartPage.Title"), () => SelectAndNavigate("today"), Icons.ListGlyph("newspaper"), VirtualKey.Number0));
        go.Items.Add(Item(Loc.T("Browser", "Location.AllContent"), () => SelectAndNavigate("allContent"), "", VirtualKey.Number1));
        go.Items.Add(Item(Loc.T("Browser", "Location.Bookmarks"), () => SelectAndNavigate("bookmarks"), "", VirtualKey.Number2));

        go.Items.Add(new MenuFlyoutSeparator());
        go.Items.Add(Item(Loc.T("Browser", "AddressBar.Back"), () => GoBackPage(), "\uE72B", VirtualKey.Left, VirtualKeyModifiers.Menu));
        go.Items.Add(Item(Loc.T("Mac", "Menu.Forward"), () => GoForwardPage(), "\uE72A", VirtualKey.Right, VirtualKeyModifiers.Menu));

        var help = new MenuBarItem { Title = Loc.T("Mac", "Menu.Help") };
        help.Items.Add(Item(Loc.T("Mac", "Menu.About", "Reader"), () => _ = Present(new AboutDialog()), "\uE946"));

        foreach (var item in new[] { file, edit, view, go, help }) Menu.Items.Add(item);
    }

    void SelectAndNavigate(string target)
    {
        if (ReaderBackButton.Visibility == Visibility.Visible) CloseGridReader();
        location = target;
        Sidebar.SelectedItem = null;
        pageTitle = Loc.T("Browser", target switch
        {
            "allContent" => "Location.AllContent",
            "bookmarks" => "Location.Bookmarks",
            _ => "StartPage.Title",
        });
        PageTitle.Text = pageTitle;
        SelectLocation(target);
        _ = LoadContent();
    }

    void OnContentContextRequested(UIElement sender, ContextRequestedEventArgs e)
    {
        if ((e.OriginalSource as FrameworkElement)?.DataContext is not ContentItem item) return;
        var menu = new MenuFlyout();
        menu.Items.Add(Item(Loc.T("Articles", "Article.OpenInBrowser"), () => OpenLink(item.Url), ""));
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(Item(item.Read ? Loc.T("Articles", "Article.MarkUnread") : Loc.T("Articles", "Article.MarkRead"), () =>
        {
            item.Read = !item.Read;
            _ = engine.Call("markRead", new JsonObject { ["id"] = item.Id, ["read"] = item.Read });
            if (item == openItem) UpdateReaderToolbar();
        }, item.Read ? "" : ""));
        menu.Items.Add(Item(item.Bookmarked ? Loc.T("Articles", "Article.RemoveBookmark") : Loc.T("Articles", "Article.Bookmark"), () =>
        {
            item.Bookmarked = !item.Bookmarked;
            _ = engine.Call("toggleBookmark", new JsonObject { ["id"] = item.Id });
            if (item == openItem) UpdateReaderToolbar();
        }, item.Bookmarked ? "" : ""));
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(Item(Loc.T("Articles", "Article.CopyLink"), () =>
        {
            var package = new DataPackage();
            package.SetText(item.Url);
            Clipboard.SetContent(package);
        }, ""));
        if (IsBookmarksPage(location) && item.Bookmarked)
        {
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(Item(Loc.T("Articles", "Article.BookmarkDetails"), () => _ = EditBookmarkDetails(item), "\uE70F"));
            var folders = sidebarItems.FirstOrDefault(node => node.Location == "bookmarks")?.Children.Where(node => node.FolderId != null).ToList() ?? [];
            if (folders.Count > 0)
            {
                var move = new MenuFlyoutSubItem { Text = Loc.T("Articles", "Article.MoveToFolder"), Icon = new FontIcon { Glyph = "\uE8DE" } };
                foreach (var folder in folders.Where(folder => folder.Location != location))
                {
                    var folderId = folder.FolderId;
                    move.Items.Add(Item(folder.Title, () => _ = engine.Call("moveBookmark", new JsonObject { ["articleID"] = item.Id, ["folderID"] = folderId }), folder.Glyph));
                }
                menu.Items.Add(move);
            }
        }
        ShowContextMenu(menu, sender, e);
    }

    void OnSidebarContextRequested(UIElement sender, ContextRequestedEventArgs e)
    {
        if ((e.OriginalSource as FrameworkElement)?.DataContext is not SidebarItem item || item.IsGroup) return;
        var menu = new MenuFlyout();
        var isBookmarksPage = IsBookmarksPage(item.Location);
        if (item.Location != "today" && !isBookmarksPage)
            menu.Items.Add(Item(Loc.T("Articles", "MarkAllRead"), () => _ = engine.Call("markAllRead", new JsonObject { ["location"] = item.Location }), ""));
        if (!isBookmarksPage)
            menu.Items.Add(Item(Loc.T("Articles", "Scroll.Refresh"), () => _ = Refresh(item.Location == "today" ? "allContent" : item.Location), ""));
        if (item.Location == "bookmarks")
        {
            menu.Items.Add(Item(Loc.T("Articles", "Folders.New"), () => _ = EditBookmarkFolder(null), "\uE8F4"));
        }
        if (item.FolderId != null)
        {
            menu.Items.Add(Item(Loc.T("Articles", "FolderHeader.Edit"), () => _ = EditBookmarkFolder(item), "\uE70F"));
            menu.Items.Add(Item(Loc.T("Articles", "FolderMenu.Delete"), () => _ = DeleteBookmarkFolder(item), "\uE74D"));
        }
        if (item.TagId is { } tagId)
        {
            menu.Items.Add(Item(Loc.T("Articles", "TagMenu.Rename"), () => _ = RenameBookmarkTag(item), "\uE70F"));
            menu.Items.Add(Item(Loc.T("Articles", "TagMenu.Delete"), async () =>
            {
                await engine.Call("deleteBookmarkTag", new JsonObject { ["id"] = tagId });
                await LeaveIfRemoved(item.Location);
            }, "\uE74D"));
        }
        if (menu.Items.Count == 0) return;
        if (item.ListId != null)
        {
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(Item(Loc.T("Lists", "ListMenu.Edit"), () => _ = EditList(item), "\uE70F"));
            menu.Items.Add(Item(Loc.T("Lists", "ListMenu.Rules"), () => _ = EditListRules(item), "\uE71C"));
            menu.Items.Add(Item(Loc.T("Lists", "ListMenu.Delete"), () => _ = DeleteList(item), "\uE74D"));
        }
        if (item.Feed is { } feed)
        {
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(Item(Loc.T("Feeds", "FeedMenu.Edit"), () => _ = EditFeed(feed, EditFeedDialog.Tab.About), "\uE70F"));
            menu.Items.Add(Item(Loc.T("Feeds", "FeedMenu.Rules"), () => _ = EditFeed(feed, EditFeedDialog.Tab.Rules), "\uE71C"));
            menu.Items.Add(Item(Loc.T("Feeds", "FeedMenu.AddToList"), () => _ = EditFeed(feed, EditFeedDialog.Tab.Lists), "\uE8F4"));
            menu.Items.Add(Item(Loc.T("Feeds", feed.Notifies ? "FeedHeader.Notify.Off" : "FeedHeader.Notify.On"), () => _ = SetNotifies(feed, !feed.Notifies), feed.Notifies ? "\uE7ED" : "\uEA8F"));
            menu.Items.Add(Item(Loc.T("Feeds", feed.Muted ? "FeedMenu.Unmute" : "FeedMenu.Mute"), () => _ = SetMuted(feed, !feed.Muted), feed.Muted ? "\uE767" : "\uE74F"));
            menu.Items.Add(Item(Loc.T("Articles", "Article.OpenInBrowser"), () => OpenLink(feed.SiteUrl), "\uE774"));
            menu.Items.Add(Item(Loc.T("Articles", "Article.CopyLink"), () =>
            {
                var package = new DataPackage();
                package.SetText(feed.Url);
                Clipboard.SetContent(package);
            }, "\uE71B"));
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(Item(Loc.T("Feeds", "FeedMenu.Unfollow"), () => _ = ConfirmUnfollow(feed), "\uE738"));
        }
        ShowContextMenu(menu, sender, e);
    }

    static void ShowContextMenu(MenuFlyout menu, UIElement sender, ContextRequestedEventArgs e)
    {
        if (e.TryGetPosition(sender, out var point)) menu.ShowAt(sender, point);
        else menu.ShowAt((FrameworkElement)e.OriginalSource);
        e.Handled = true;
    }

    // MARK: - Chrome

    void LabelToolbar()
    {
        Label(SidebarButton, Loc.T("Mac", "Menu.ShowSidebar"));
        Label(ShowSidebarButton, Loc.T("Mac", "Menu.ShowSidebar"));
        Label(AddFeedButton, Loc.T("Feeds", "AddFeed.Title"));
        Label(UnreadButton, Loc.T("Articles", "HideReadContent"));
        Label(StyleButton, Loc.T("Articles", "DisplayStyle"));
        Label(MarkAllReadButton, Loc.T("Articles", "MarkAllRead"));
        Label(RefreshButton, Loc.T("Articles", "Scroll.Refresh"));
        Label(CopyLinkButton, Loc.T("Articles", "Article.CopyLink"));
        Label(BrowserButton, Loc.T("Articles", "Article.OpenInBrowser"));
    }

    static void Label(Control control, string text)
    {
        ToolTipService.SetToolTip(control, text);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(control, text);
    }

    void PlaceTitle()
    {
        var centred = (TitleBarArea.ActualWidth - TitleStack.ActualWidth) / 2;
        var menusEnd = Menu.TransformToVisual(TitleBarArea).TransformPoint(new Windows.Foundation.Point(Menu.ActualWidth, 0)).X;
        var fits = centred >= menusEnd + 12 && centred + TitleStack.ActualWidth <= TitleBarArea.ActualWidth - 152 - NowPlaying.ActualWidth;
        Grid.SetColumn(TitleStack, fits ? 0 : 2);
        Grid.SetColumnSpan(TitleStack, fits ? 5 : 1);
    }

    bool presenting;

    async Task<ContentDialogResult?> Present(ContentDialog dialog)
    {
        if (presenting) return null;
        presenting = true;
        dialog.XamlRoot = Root.XamlRoot;
        dialog.RequestedTheme = Root.ActualTheme;
        try { return await dialog.ShowAsync(); }
        finally { presenting = false; }
    }

    async Task ShowMessage(string message)
    {
        var dialog = new ContentDialog { XamlRoot = Root.XamlRoot, Title = "Reader", Content = message, CloseButtonText = "OK" };
        await Present(dialog);
    }
}
