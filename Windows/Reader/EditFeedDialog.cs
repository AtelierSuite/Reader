using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Reader.Engine;

namespace Reader;

/// Edit Feed: the Mac's tabbed feed editor. Every change is saved as it's made.
public sealed class EditFeedDialog : ContentDialog
{
    public enum Tab { About, Content, Display, Rules, Lists }

    readonly EngineClient engine;
    readonly long feedId;
    readonly SelectorBar tabs = new();
    readonly ScrollViewer body = new() { Height = 440, Padding = new Thickness(0, 0, 14, 0) };
    JsonElement details;
    JsonElement lists;

    public bool Changed { get; private set; }

    public EditFeedDialog(EngineClient engine, long feedId, JsonElement lists, Tab initialTab)
    {
        this.engine = engine;
        this.feedId = feedId;
        this.lists = lists;
        Title = Loc.T("Feeds", "FeedEdit.Title");
        CloseButtonText = Loc.T("Shared.Done");
        DefaultButton = ContentDialogButton.Close;
        Resources["ContentDialogMaxWidth"] = 640.0;

        foreach (var (tab, key) in new[] { (Tab.About, "About"), (Tab.Content, "Content"), (Tab.Display, "Display"), (Tab.Rules, "Rules"), (Tab.Lists, "Lists") })
        {
            tabs.Items.Add(new SelectorBarItem { Text = Loc.T("Feeds", $"FeedEditSheet.Tab.{key}"), Tag = tab, IsSelected = tab == initialTab });
        }
        tabs.SelectionChanged += async (_, _) => await Reload();
        var stack = new StackPanel { Spacing = 10, Width = 560 };
        stack.Children.Add(tabs);
        stack.Children.Add(body);
        Content = stack;
        Loaded += async (_, _) => await Reload();
    }

    int reloadVersion;

    async Task Reload()
    {
        var version = ++reloadVersion;
        body.Content = null;
        var result = await engine.Call("feedDetails", new JsonObject { ["id"] = feedId });
        if (!result.Ok || version != reloadVersion) return;
        details = result.Result.Clone();
        Show();
    }

    Task Save(JsonObject changes)
    {
        Changed = true;
        changes["id"] = feedId;
        return engine.Call("updateFeed", changes);
    }

    void Show()
    {
        if (details.ValueKind != JsonValueKind.Object) return;
        var tab = tabs.SelectedItem?.Tag is Tab selected ? selected : Tab.About;
        body.Content = tab switch
        {
            Tab.Content => ContentTab(),
            Tab.Display => DisplayTab(),
            Tab.Rules => RulesTab(),
            Tab.Lists => ListsTab(),
            _ => AboutTab(),
        };
    }

    string Text(string name) => details.GetProperty(name).GetString() ?? "";

    UIElement AboutTab()
    {
        var page = Forms.Page();
        page.Children.Add(Forms.Section(Loc.T("Feeds", "FeedEdit.Name"), [
            Forms.Field(Text("title"), null, value => _ = Save(new JsonObject { ["title"] = value })),
        ]));
        var url = Forms.Field(Text("url"), null, value => _ = Save(new JsonObject { ["url"] = value }));
        url.IsReadOnly = !details.GetProperty("urlEditable").GetBoolean();
        page.Children.Add(Forms.Section(Loc.T("Feeds", "FeedEdit.URL"), [url]));
        page.Children.Add(Forms.Section(Loc.T("Feeds", "FeedEdit.Description"), [
            Forms.Field(Text("description"), null, value => _ = Save(new JsonObject { ["description"] = value }), multiline: true),
        ]));
        var iconField = Forms.Field(Text("iconURL"), "https://", value => _ = Save(new JsonObject { ["iconURL"] = value }));
        var deleteIcon = new Button { Content = Loc.T("Feeds", "FeedEdit.DeleteIcon"), IsEnabled = !details.GetProperty("defaultIcon").GetBoolean() };
        deleteIcon.Click += async (_, _) =>
        {
            deleteIcon.IsEnabled = false;
            iconField.Text = "";
            await Save(new JsonObject { ["defaultIcon"] = true });
        };
        iconField.Header = Loc.T("Feeds", "FeedEdit.IconURL");
        page.Children.Add(Forms.Section(Loc.T("Feeds", "FeedEdit.Icon"), [iconField, deleteIcon]));
        return page;
    }

    UIElement ContentTab()
    {
        var page = Forms.Page();
        if (!details.GetProperty("overridesApply").GetBoolean())
        {
            page.Children.Add(Forms.Section(null, [Forms.Note(Loc.T("Feeds", "FeedEditSheet.Content.NotApplicable"))]));
            return page;
        }
        var openModes = new[] { ("inAppViewer", Loc.T("Feeds", "FeedEdit.OpenIn.InAppViewer")), ("browser", Loc.T("Feeds", "FeedEdit.OpenIn.Browser")) };
        var openMode = Text("openMode") == "browser" ? "browser" : "inAppViewer";
        var sources = new[] { "Automatic", "FetchText", "ExtractText", "FeedText" }
            .Select(name => (char.ToLowerInvariant(name[0]) + name[1..], Loc.T("Feeds", $"FeedEdit.ArticleSource.{name}")));
        page.Children.Add(Forms.Section(Loc.T("Feeds", "FeedEdit.Viewer"), [
            Forms.Row(Loc.T("Feeds", "FeedEdit.OpenIn"), Forms.Choice(openModes, openMode, id => _ = Save(new JsonObject { ["openMode"] = id }))),
            Forms.Row(Loc.T("Feeds", "FeedEdit.ArticleSource"), Forms.Choice(sources, Text("articleSource"), id => _ = Save(new JsonObject { ["articleSource"] = id }))),
        ]));

        if (details.TryGetProperty("isGitHubReleasesFeed", out var isGitHub) && isGitHub.ValueKind == JsonValueKind.True)
        {
            var hidesPrereleases = details.TryGetProperty("hidesPrereleases", out var value) && value.ValueKind == JsonValueKind.True;
            page.Children.Add(Forms.Section("GitHub", [
                Forms.Row(Loc.T("Feeds", "FeedEditSheet.Content.HidePrereleases"), Forms.Switch(hidesPrereleases, on => _ = Save(new JsonObject { ["hidesPrereleases"] = on }))),
            ]));
        }
        if (details.TryGetProperty("isLetterboxdFeed", out var isLetterboxd) && isLetterboxd.ValueKind == JsonValueKind.True)
        {
            var hidesWatched = details.TryGetProperty("hidesWatched", out var value) && value.ValueKind == JsonValueKind.True;
            page.Children.Add(Forms.Section("Letterboxd", [
                Forms.Row(Loc.T("Feeds", "FeedEditSheet.Content.HideWatched"), Forms.Switch(hidesWatched, on => _ = Save(new JsonObject { ["hidesWatched"] = on }))),
            ]));
        }

        var current = details.GetProperty("override");
        var state = new JsonObject
        {
            ["enabled"] = current.GetProperty("enabled").GetBoolean(),
            ["title"] = current.GetProperty("title").GetString(),
            ["body"] = current.GetProperty("body").GetString(),
            ["author"] = current.GetProperty("author").GetString(),
        };
        var fields = details.GetProperty("fields").EnumerateArray()
            .Select(field => (field.GetProperty("id").GetString()!, field.GetProperty("name").GetString()!)).ToList();
        var pickers = new StackPanel { Spacing = 10, Visibility = state["enabled"]!.GetValue<bool>() ? Visibility.Visible : Visibility.Collapsed };
        void SaveOverride() => _ = Save(new JsonObject { ["override"] = JsonNode.Parse(state.ToJsonString()) });
        foreach (var (key, label) in new[] { ("title", "Title"), ("body", "Body"), ("author", "Author") })
        {
            pickers.Children.Add(Forms.Row(Loc.T("Feeds", $"FeedEdit.ContentOverrides.{label}"),
                Forms.Choice(fields, state[key]!.GetValue<string>(), id => { state[key] = id; SaveOverride(); })));
        }
        page.Children.Add(Forms.Section(Loc.T("Feeds", "FeedEdit.ContentOverrides"), [
            Forms.Row(Loc.T("Feeds", "FeedEdit.ContentOverrides.Enable"), Forms.Switch(state["enabled"]!.GetValue<bool>(), on =>
            {
                state["enabled"] = on;
                pickers.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
                SaveOverride();
            })),
            pickers,
        ], Loc.T("Feeds", "FeedEdit.ContentOverrides.Footer")));
        return page;
    }

    UIElement DisplayTab()
    {
        var page = Forms.Page();
        var stored = details.GetProperty("style");
        var styles = details.GetProperty("styles").EnumerateArray()
            .SelectMany(section => section.GetProperty("styles").EnumerateArray()
                .Select(style => (style.GetProperty("id").GetString()!, $"{section.GetProperty("title").GetString()} – {style.GetProperty("name").GetString()}")))
            .ToList();
        var selected = stored.ValueKind == JsonValueKind.String ? stored.GetString()! : "inbox";
        var picker = Forms.Choice(styles, selected, id => { selected = id; _ = Save(new JsonObject { ["style"] = id }); }, 280);
        var pickerRow = Forms.Row(Loc.T("Articles", "DisplayStyle"), picker);
        pickerRow.Visibility = stored.ValueKind == JsonValueKind.String ? Visibility.Visible : Visibility.Collapsed;
        page.Children.Add(Forms.Section(Loc.T("Articles", "DisplayStyle"), [
            Forms.Row(Loc.T("Feeds", "FeedEditSheet.Display.UseCustom"), Forms.Switch(stored.ValueKind == JsonValueKind.String, on =>
            {
                pickerRow.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
                _ = Save(new JsonObject { ["style"] = on ? selected : null });
            })),
            pickerRow,
        ], Loc.T("Feeds", "FeedEditSheet.Display.Footer")));
        return page;
    }

    UIElement RulesTab()
    {
        var page = Forms.Page();
        List<string> Words(string name) => details.GetProperty(name).EnumerateArray().Select(word => word.GetString()!).ToList();
        var add = Loc.T("Feeds", "FeedRules.Add");
        page.Children.Add(Forms.WordList(Loc.T("Feeds", "FeedRules.AllowedKeywords"), Loc.T("Feeds", "FeedRules.AllowedKeywordPlaceholder"), add,
            Loc.T("Feeds", "FeedRules.AllowedKeywords.Footer"), Words("allowedKeywords"),
            words => _ = Save(new JsonObject { ["allowedKeywords"] = new JsonArray(words.Select(w => (JsonNode)w!).ToArray()) })));
        page.Children.Add(Forms.WordList(Loc.T("Feeds", "FeedRules.MutedKeywords"), Loc.T("Feeds", "FeedRules.KeywordPlaceholder"), add,
            Loc.T("Feeds", "FeedRules.MutedKeywords.Footer"), Words("mutedKeywords"),
            words => _ = Save(new JsonObject { ["mutedKeywords"] = new JsonArray(words.Select(w => (JsonNode)w!).ToArray()) })));
        page.Children.Add(Forms.WordList(Loc.T("Feeds", "FeedRules.MutedAuthors"), Loc.T("Feeds", "FeedRules.AuthorPlaceholder"), add,
            Loc.T("Feeds", "FeedRules.MutedAuthors.Footer"), Words("mutedAuthors"),
            words => _ = Save(new JsonObject { ["mutedAuthors"] = new JsonArray(words.Select(w => (JsonNode)w!).ToArray()) }),
            Words("authors")));
        return page;
    }

    UIElement ListsTab()
    {
        var page = Forms.Page();
        var member = details.GetProperty("listIDs").EnumerateArray().Select(id => id.GetInt64()).ToHashSet();
        var rows = new List<UIElement>();
        foreach (var list in lists.EnumerateArray())
        {
            var id = list.GetProperty("id").GetInt64();
            var row = new CheckBox { IsChecked = member.Contains(id) };
            var label = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
            label.Children.Add(new FontIcon { Glyph = Icons.ListGlyph(list.GetProperty("icon").GetString()), FontSize = 16, Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["AccentTextFillColorPrimaryBrush"] });
            label.Children.Add(new TextBlock { Text = list.GetProperty("name").GetString() });
            row.Content = label;
            row.Click += (_, _) =>
            {
                Changed = true;
                _ = engine.Call("setListMembership", new JsonObject { ["feedID"] = feedId, ["listID"] = id, ["member"] = row.IsChecked == true });
            };
            rows.Add(row);
        }
        if (rows.Count == 0) rows.Add(Forms.Note(Loc.T("Lists", "AddToList.NoLists")));
        page.Children.Add(Forms.Section(null, rows));

        var name = new TextBox { PlaceholderText = Loc.T("Lists", "ListEdit.NamePlaceholder") };
        var create = new Button { Content = Loc.T("Lists", "AddToList.NewList") };
        create.Click += async (_, _) =>
        {
            if (name.Text.Trim().Length == 0) return;
            var result = await engine.Call("saveList", new JsonObject { ["name"] = name.Text, ["icon"] = "newspaper", ["feedIDs"] = new JsonArray(feedId) });
            if (!result.Ok) return;
            Changed = true;
            var sidebar = await engine.Call("sidebar");
            if (sidebar.Ok) lists = sidebar.Result.GetProperty("lists").Clone();
            await Reload();
        };
        var entry = new Grid { ColumnSpacing = 8 };
        entry.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        entry.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        entry.Children.Add(name);
        Grid.SetColumn(create, 1);
        entry.Children.Add(create);
        page.Children.Add(Forms.Section(Loc.T("Lists", "AddToList.NewList"), [entry]));
        return page;
    }
}
