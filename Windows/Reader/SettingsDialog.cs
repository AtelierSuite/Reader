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
    ];

    readonly EngineClient engine;
    readonly SelectorBar tabs = new();
    readonly ScrollViewer body = new() { Height = 440, Padding = new Thickness(0, 0, 14, 0) };
    readonly Func<Task> importOPML;
    readonly Func<Task> exportOPML;
    JsonElement values;

    public bool Changed { get; private set; }

    public SettingsDialog(EngineClient engine, Func<Task> importOPML, Func<Task> exportOPML)
    {
        this.engine = engine;
        this.importOPML = importOPML;
        this.exportOPML = exportOPML;
        Title = Loc.T("Tabs.Settings");
        CloseButtonText = Loc.T("Shared.Done");
        DefaultButton = ContentDialogButton.Close;
        Resources["ContentDialogMaxWidth"] = 640.0;
        foreach (var key in new[] { "Refreshing", "Browsing", "Data" })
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
        _ = engine.Call("setDefault", new JsonObject { ["key"] = key, ["value"] = value });
    }

    void Show()
    {
        if (values.ValueKind != JsonValueKind.Object) return;
        body.Content = (tabs.SelectedItem?.Tag as string) switch
        {
            "Browsing" => Browsing(),
            "Data" => Data(),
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

    UIElement Browsing()
    {
        var page = Forms.Page();
        var modes = new[] { ("inAppViewer", S("LinkOpenMode.InAppViewer")), ("browser", S("LinkOpenMode.Browser")) };
        page.Children.Add(Forms.Section(S("Section.Browsing"), [
            Forms.Row(S("ContentOpenMode"), Forms.Choice(modes, Text("Reading.LinkOpenMode", "inAppViewer"), id => Set("Reading.LinkOpenMode", id))),
        ], S("LinkOpenMode.Footer")));
        return page;
    }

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

        var logs = new Button { Content = S("Section.Logs") + "…" };
        logs.Click += async (_, _) =>
        {
            var result = await engine.Call("init");
            var storage = result.Ok ? Json.String(result.Result, "storage") : null;
            if (storage != null) _ = Windows.System.Launcher.LaunchFolderPathAsync(Path.Combine(storage, "Logs"));
        };
        page.Children.Add(Forms.Section(S("Section.Logs"), [logs], D("Logs.Footer")));
        return page;
    }
}
