using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Reader.Engine;

namespace Reader;

/// Settings: the Mac's Refreshing, Browsing and Data panes, less what needs Apple's services.
public sealed class SettingsDialog : ContentDialog
{
    public static readonly string[] Keys =
    [
        "App.FetchOnStartup", "FeedRefresh.PreloadArticleImagesMode", "BackgroundRefresh.Cooldown",
        "BackgroundRefresh.Enabled", "BackgroundRefresh.Interval", "Reading.LinkOpenMode",
        "Cleanup.Automatic.Enabled", "Cleanup.Automatic.Cutoff", "Cleanup.Automatic.IncludeBookmarks",
        "Display.UnreadBadgeMode", "Articles.BatchingMode", "Display.ScrollMarkAsRead", "Articles.DoomscrollingMode",
        ExcludedSites.StorageKey, "Instagram.HideReels", "Notifications.Enabled", "Notifications.CheckInterval",
        "Podcast.AutoDownload.Enabled", "Podcast.AutoDownload.KeepCount",
        "HatenaBookmark.ShowCommentsEverywhere",
    ];

    readonly EngineClient engine;
    readonly SelectorBar tabs = new();
    readonly ScrollViewer body = new() { Height = 440, Padding = new Thickness(0, 0, 14, 0) };
    readonly Func<Task> importOPML;
    readonly Func<Task> exportOPML;
    readonly Func<string, (string Title, string Glyph)> describe;
    JsonElement values;

    public bool Changed { get; private set; }

    public IReadOnlyCollection<Feed> Feeds { get; init; } = [];

    public SettingsDialog(EngineClient engine, Func<Task> importOPML, Func<Task> exportOPML, Func<string, (string Title, string Glyph)> describe)
    {
        this.engine = engine;
        this.describe = describe;
        this.importOPML = importOPML;
        this.exportOPML = exportOPML;
        Title = Loc.T("Tabs.Settings");
        CloseButtonText = Loc.T("Shared.Done");
        DefaultButton = ContentDialogButton.Close;
        Resources["ContentDialogMaxWidth"] = 640.0;
        foreach (var key in new[] { "Refreshing", "Notifications", "Browsing", "Sidebar", "Integrations", "Data" })
        {
            tabs.Items.Add(new SelectorBarItem { Text = S($"Section.{key}"), Tag = key, IsSelected = key == "Refreshing" });
        }
        tabs.SelectionChanged += (_, _) => Show();
        var stack = new StackPanel { Spacing = 10, Width = 560 };
        stack.Children.Add(tabs);
        stack.Children.Add(body);
        Content = stack;
        Loaded += async (_, _) =>
        {
            var result = await engine.Call("defaults", new JsonObject { ["keys"] = new JsonArray(Keys.Select(k => (JsonNode)k!).ToArray()) });
            if (!result.Ok) return;
            values = result.Result.Clone();
            Show();
        };
    }

    static string S(string key) => Loc.T("Settings", key);
    static string D(string key) => Loc.T("DataManagement", key);

    bool Bool(string key, bool fallback)
    {
        var value = values.GetProperty(key);
        return value.ValueKind switch { JsonValueKind.True => true, JsonValueKind.False => false, JsonValueKind.Number => value.GetInt32() != 0, _ => fallback };
    }

    string Text(string key, string fallback) =>
        values.GetProperty(key) is { ValueKind: JsonValueKind.String } value ? value.GetString()! : fallback;

    int Number(string key, int fallback) =>
        values.GetProperty(key) is { ValueKind: JsonValueKind.Number } value ? value.GetInt32() : fallback;

    void Set(string key, JsonNode? value)
    {
        Changed = true;
        var updated = JsonNode.Parse(values.GetRawText())!.AsObject();
        updated[key] = value?.DeepClone();
        values = JsonSerializer.SerializeToElement(updated);
        _ = engine.Call("setDefault", new JsonObject { ["key"] = key, ["value"] = value });
    }

    void Show()
    {
        if (values.ValueKind != JsonValueKind.Object) return;
        body.Content = (tabs.SelectedItem?.Tag as string) switch
        {
            "Browsing" => Browsing(),
            "Data" => Data(),
            "Sidebar" => Sidebar(),
            "Notifications" => Notifications(),
            "Integrations" => new IntegrationsPage(engine, body, key => Bool(key, false), Set).Page(),
            _ => Refreshing(),
        };
    }

    UIElement Refreshing()
    {
        var page = Forms.Page();
        var cooldowns = new[] { ("off", "Off"), ("oneMinute", "1min"), ("fiveMinutes", "5min"), ("tenMinutes", "10min"), ("thirtyMinutes", "30min"), ("oneHour", "1hour") }
            .Select(c => (c.Item1, S($"RefreshCooldown.{c.Item2}")));
        page.Children.Add(Forms.Section(S("Section.WhenAppOpen"), [
            Forms.Row(S("FetchOnStartup"), Forms.Switch(Bool("App.FetchOnStartup", true), on => Set("App.FetchOnStartup", on))),
            Forms.Row(S("FetchImages"), Forms.Switch(Text("FeedRefresh.PreloadArticleImagesMode", "wifiOnly") != "off",
                on => Set("FeedRefresh.PreloadArticleImagesMode", on ? "always" : "off"))),
            Forms.Row(S("FetchCooldown"), Forms.Choice(cooldowns, Text("BackgroundRefresh.Cooldown", "fiveMinutes"), id => Set("BackgroundRefresh.Cooldown", id))),
        ], S("RefreshCooldown.Footer")));

        var intervals = new[] { (15, "15min"), (30, "30min"), (60, "1hour"), (240, "4hours"), (480, "8hours"), (720, "12hours"), (1440, "24hours") }
            .Select(i => (i.Item1.ToString(), S($"Refresh.{i.Item2}")));
        var interval = Forms.Choice(intervals, Number("BackgroundRefresh.Interval", 240).ToString(), id => Set("BackgroundRefresh.Interval", int.Parse(id)));
        interval.IsEnabled = Bool("BackgroundRefresh.Enabled", true);
        page.Children.Add(Forms.Section(null, [
            Forms.Row(S("FetchContentPeriodically"), Forms.Switch(Bool("BackgroundRefresh.Enabled", true), on =>
            {
                interval.IsEnabled = on;
                Set("BackgroundRefresh.Enabled", on);
            })),
            Forms.Row(S("FetchInterval"), interval),
        ]));
        return page;
    }

    UIElement Notifications()
    {
        var page = Forms.Page();
        var enabled = Bool("Notifications.Enabled", true);
        var interval = Forms.Choice([("30", S("Refresh.30min")), ("60", S("Refresh.1hour"))],
            Number("Notifications.CheckInterval", 60) == 30 ? "30" : "60", id => Set("Notifications.CheckInterval", int.Parse(id)));
        interval.IsEnabled = enabled;
        var feedList = new StackPanel { Spacing = 2 };
        foreach (var feed in Feeds.OrderBy(feed => feed.Title, StringComparer.CurrentCultureIgnoreCase))
        {
            var label = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
            label.Children.Add(new Border { Width = 18, Height = 18, CornerRadius = new CornerRadius(4), Child = new Image { Source = FeedIcons.For(feed) } });
            label.Children.Add(new TextBlock { Text = feed.Title, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center });
            var toggle = new CheckBox { Content = label, IsChecked = feed.Notifies };
            toggle.Click += (_, _) =>
            {
                feed.Notifies = toggle.IsChecked == true;
                Changed = true;
                _ = engine.Call("updateFeed", new JsonObject { ["id"] = feed.Id, ["notifies"] = feed.Notifies });
            };
            feedList.Children.Add(toggle);
        }
        feedList.IsHitTestVisible = enabled;
        feedList.Opacity = enabled ? 1 : 0.5;
        page.Children.Add(Forms.Section(S("Section.Notifications"), [
            Forms.Row(S("Notifications.Enabled"), Forms.Switch(enabled, on =>
            {
                interval.IsEnabled = on;
                feedList.IsHitTestVisible = on;
                feedList.Opacity = on ? 1 : 0.5;
                Set("Notifications.Enabled", on);
            })),
            Forms.Row(S("Notifications.CheckInterval"), interval),
        ]));
        page.Children.Add(Forms.Section(S("Notifications.Feeds"), [feedList]));
        return page;
    }

    UIElement Browsing()
    {
        var page = Forms.Page();
        page.Children.Add(Forms.Section(null, [
            Forms.Row(S("UnreadBadgeMode"), Forms.Switch(Text("Display.UnreadBadgeMode", "none") == "homeScreenOnly",
                on => Set("Display.UnreadBadgeMode", on ? "homeScreenOnly" : "none"))),
        ]));

        var doomscrolling = Bool("Articles.DoomscrollingMode", false);
        var batching = Forms.Choice(new[] { "day1", "day3", "week1", "items25", "items50", "items100", "off" }
            .Select(id => (id, S($"Batching.{BatchingName(id)}"))), Text("Articles.BatchingMode", "items25"), id => Set("Articles.BatchingMode", id));
        batching.IsEnabled = !doomscrolling;
        page.Children.Add(Forms.Section(null, [Forms.Row(S("BatchingMode"), batching)], S("Batching.Footer")));

        var scrollMarks = Forms.Switch(Bool("Display.ScrollMarkAsRead", false), on => Set("Display.ScrollMarkAsRead", on));
        scrollMarks.IsEnabled = !doomscrolling;
        page.Children.Add(Forms.Section(S("Section.Scrolling"), [Forms.Row(S("ScrollMarkAsRead"), scrollMarks)]));
        page.Children.Add(Forms.Section(S("Section.Doomscrolling"), [
            Forms.Row(S("Doomscrolling.Enable"), Forms.Switch(doomscrolling, on =>
            {
                batching.IsEnabled = !on;
                scrollMarks.IsEnabled = !on;
                Set("Articles.DoomscrollingMode", on);
            })),
        ]));

        var modes = new[] { ("inAppViewer", S("LinkOpenMode.InAppViewer")), ("browser", S("LinkOpenMode.Browser")) };
        var excluded = new Button { Content = S("ExcludedSites.Edit") + "…" };
        excluded.IsEnabled = Text("Reading.LinkOpenMode", "inAppViewer") != "browser";
        excluded.Click += async (_, _) =>
        {
            var editor = new ExcludedSitesEditor(values.GetProperty(ExcludedSites.StorageKey));
            body.Content = editor.Page(domains =>
            {
                Set(ExcludedSites.StorageKey, domains == null ? null : new JsonArray(domains.Select(domain => (JsonNode)domain!).ToArray()));
            }, async () =>
            {
                var result = await engine.Call("defaults", new JsonObject { ["keys"] = new JsonArray(Keys.Select(k => (JsonNode)k!).ToArray()) });
                if (result.Ok) values = result.Result.Clone();
                Show();
            });
            await Task.CompletedTask;
        };
        page.Children.Add(Forms.Section(S("Section.Browsing"), [
            Forms.Row(S("ContentOpenMode"), Forms.Choice(modes, Text("Reading.LinkOpenMode", "inAppViewer"), id =>
            {
                excluded.IsEnabled = id != "browser";
                Set("Reading.LinkOpenMode", id);
            })),
            Forms.Row(S("ExcludedSites"), excluded),
        ], S("LinkOpenMode.Footer")));
        page.Children.Add(Forms.Section(S("Section.Conversations"), [
            Forms.Row(S("HatenaBookmarkComments"), Forms.Switch(Bool("HatenaBookmark.ShowCommentsEverywhere", false), on => Set("HatenaBookmark.ShowCommentsEverywhere", on))),
        ], S("HatenaBookmarkComments.Footer")));
        return page;
    }

    UIElement Sidebar()
    {
        var page = Forms.Page();
        var rows = new System.Collections.ObjectModel.ObservableCollection<UIElement>();
        var list = new ListView
        {
            ItemsSource = rows,
            CanReorderItems = true,
            AllowDrop = true,
            SelectionMode = ListViewSelectionMode.None,
            MaxHeight = 300,
            BorderThickness = new Thickness(1),
            BorderBrush = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"],
            CornerRadius = new CornerRadius(6),
        };
        var reset = new Button { Content = Loc.T("Home", "Today.QuickAccess.Reset") };
        async Task Load()
        {
            var result = await engine.Call("quickAccess");
            if (!result.Ok) return;
            rows.Clear();
            foreach (var entry in result.Result.GetProperty("items").EnumerateArray())
            {
                var id = entry.GetProperty("id").GetString()!;
                var (title, glyph) = describe(entry.GetProperty("location").GetString()!);
                var label = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
                label.Children.Add(new FontIcon { Glyph = glyph, FontSize = 14 });
                label.Children.Add(new TextBlock { Text = title });
                var check = new CheckBox { Content = label, IsChecked = !entry.GetProperty("hidden").GetBoolean(), Tag = id };
                check.Click += (_, _) =>
                {
                    Changed = true;
                    reset.IsEnabled = true;
                    _ = engine.Call("setQuickAccessHidden", new JsonObject { ["id"] = id, ["hidden"] = check.IsChecked != true });
                };
                rows.Add(check);
            }
            reset.IsEnabled = result.Result.GetProperty("customized").GetBoolean();
        }
        list.DragItemsCompleted += (_, _) =>
        {
            Changed = true;
            reset.IsEnabled = true;
            var ids = rows.OfType<CheckBox>().Select(check => (JsonNode)(string)check.Tag!).ToArray();
            _ = engine.Call("saveQuickAccessOrder", new JsonObject { ["ids"] = new JsonArray(ids) });
        };
        reset.Click += async (_, _) =>
        {
            Changed = true;
            await engine.Call("resetQuickAccess");
            await Load();
        };
        _ = Load();
        page.Children.Add(Forms.Section(Loc.T("Home", "Today.QuickAccess.Title"), [list, reset], Loc.T("Home", "Today.QuickAccess.Footer")));
        return page;
    }

    static string FormatBytes(long bytes)
    {
        string[] units = ["bytes", "KB", "MB", "GB", "TB"];
        double value = bytes;
        var unit = 0;
        while (value >= 1000 && unit < units.Length - 1)
        {
            value /= 1000;
            unit++;
        }
        return unit == 0 ? $"{bytes} {units[0]}" : $"{value:0.#} {units[unit]}";
    }

    static string BatchingName(string id) => id switch
    {
        "day1" => "Day1", "day3" => "Day3", "week1" => "Week1",
        "items25" => "Items25", "items50" => "Items50", "items100" => "Items100", _ => "Off",
    };

    UIElement Data()
    {
        var page = Forms.Page();
        var cutoffs = new[] { ("last24Hours", "Last24Hours"), ("last7Days", "Last7Days"), ("last30Days", "Last30Days") }
            .Select(c => (c.Item1, D($"Cleanup.{c.Item2}"))).ToList();
        var cutoff = Forms.Choice(cutoffs, Text("Cleanup.Automatic.Cutoff", "last30Days"), id => Set("Cleanup.Automatic.Cutoff", id));
        var includeBookmarks = new CheckBox { Content = D("Cleanup.Automatic.IncludeBookmarks"), IsChecked = Bool("Cleanup.Automatic.IncludeBookmarks", false) };
        includeBookmarks.Click += (_, _) => Set("Cleanup.Automatic.IncludeBookmarks", includeBookmarks.IsChecked == true);
        var automatic = Bool("Cleanup.Automatic.Enabled", false);
        cutoff.IsEnabled = includeBookmarks.IsEnabled = automatic;

        var manual = new DropDownButton { Content = D("Cleanup.Title") + "…" };
        var choices = new MenuFlyout();
        foreach (var (id, name) in cutoffs)
        {
            var item = new MenuFlyoutItem { Text = name };
            item.Click += async (_, _) =>
            {
                manual.IsEnabled = false;
                await engine.Job("cleanup", new JsonObject { ["cutoff"] = id });
                manual.IsEnabled = true;
                manual.Content = D("Cleanup.Success");
                Changed = true;
            };
            choices.Items.Add(item);
        }
        manual.Flyout = choices;

        page.Children.Add(Forms.Section(D("Cleanup.Title"), [
            Forms.Row(D("Cleanup.Automatic.Enabled"), Forms.Switch(automatic, on =>
            {
                cutoff.IsEnabled = includeBookmarks.IsEnabled = on;
                Set("Cleanup.Automatic.Enabled", on);
            })),
            Forms.Row(D("Cleanup.Automatic.Picker"), cutoff),
            includeBookmarks,
            Forms.Note(D("Cleanup.Automatic.Footer")),
            manual,
        ]));

        var import = new Button { Content = D("ImportOPML") + "…" };
        import.Click += async (_, _) => { Hide(); await importOPML(); };
        var export = new Button { Content = D("ExportOPML") + "…" };
        export.Click += async (_, _) => { Hide(); await exportOPML(); };
        var opml = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        opml.Children.Add(import);
        opml.Children.Add(export);
        page.Children.Add(Forms.Section(D("Section.OPML"), [opml], D("OPML.Footer")));

        var storageText = new TextBlock { Foreground = Forms.Secondary, VerticalAlignment = VerticalAlignment.Center };
        var deleteDownloads = new Button { Content = Loc.T("Podcast", "Downloads.DeleteAll") + "…", IsEnabled = false };
        async Task LoadStorage()
        {
            var result = await engine.Call("podcastStorage");
            var bytes = result.Ok ? result.Result.GetProperty("bytes").GetInt64() : 0;
            storageText.Text = FormatBytes(bytes);
            deleteDownloads.IsEnabled = bytes > 0;
        }
        var confirm = new Button { Content = Loc.T("Podcast", "Downloads.DeleteAll.Confirm") };
        var confirmPanel = new StackPanel { Spacing = 10, MaxWidth = 300 };
        confirmPanel.Children.Add(new TextBlock { Text = Loc.T("Podcast", "Downloads.DeleteAll.ConfirmTitle"), FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
        confirmPanel.Children.Add(new TextBlock { Text = Loc.T("Podcast", "Downloads.DeleteAll.ConfirmMessage"), TextWrapping = TextWrapping.Wrap });
        confirmPanel.Children.Add(confirm);
        var confirmFlyout = new Flyout { Content = confirmPanel };
        deleteDownloads.Flyout = confirmFlyout;
        confirm.Click += async (_, _) =>
        {
            confirmFlyout.Hide();
            await engine.Call("deleteAllPodcastDownloads");
            PodcastDownloads.Shared.ForgetAll();
            await LoadStorage();
        };
        _ = LoadStorage();
        var keepCount = Forms.Choice(new[] { 1, 2, 3, 5, 0 }.Select(count => (count.ToString(), count == 0 ? Loc.T("Podcast", "Downloads.Auto.Keep.All") : count.ToString())),
            Number("Podcast.AutoDownload.KeepCount", 3).ToString(), async id =>
            {
                Set("Podcast.AutoDownload.KeepCount", int.Parse(id));
                await engine.Call("removeSurplusAutoDownloads");
                await LoadStorage();
            });
        var keepRow = Forms.Row(Loc.T("Podcast", "Downloads.Auto.Keep"), keepCount);
        keepRow.Visibility = Bool("Podcast.AutoDownload.Enabled", false) ? Visibility.Visible : Visibility.Collapsed;
        page.Children.Add(Forms.Section(Loc.T("Podcast", "Downloads.Title"), [
            Forms.Row(Loc.T("Podcast", "Downloads.StorageUsed"), storageText),
            deleteDownloads,
            Forms.Row(Loc.T("Podcast", "Downloads.Auto"), Forms.Switch(Bool("Podcast.AutoDownload.Enabled", false), on =>
            {
                keepRow.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
                Set("Podcast.AutoDownload.Enabled", on);
            })),
            keepRow,
        ]));

        var logs = new Button { Content = S("Section.Logs") + "…" };
        logs.Click += async (_, _) =>
        {
            var result = await engine.Call("exportLogs");
            var directory = result.Ok ? Json.String(result.Result, "directory") : null;
            if (directory != null) await Windows.System.Launcher.LaunchFolderPathAsync(directory);
        };
        page.Children.Add(Forms.Section(S("Section.Logs"), [logs], D("Logs.Footer")));
        return page;
    }
}
