using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Reader.Engine;

namespace Reader;

/// Create List and Edit List: a name, an icon and the feeds in the list, as the Mac's list sheet has.
public sealed class ListEditDialog : ContentDialog
{
    readonly EngineClient engine;
    readonly long? listId;
    readonly TextBox name = new();
    readonly GridView icons = new() { SelectionMode = ListViewSelectionMode.Single, MaxHeight = 150 };
    readonly StackPanel feedRows = new() { Spacing = 2 };
    readonly HashSet<long> members = new();

    public bool Saved { get; private set; }

    public ListEditDialog(EngineClient engine, IEnumerable<Feed> feeds, long? listId = null, string currentName = "", string? currentIcon = null, IEnumerable<long>? feedIds = null)
    {
        this.engine = engine;
        this.listId = listId;
        Title = Loc.T("Lists", listId == null ? "ListEdit.Title.New" : "ListEdit.Title.Edit");
        PrimaryButtonText = Loc.T("Shared.Done");
        CloseButtonText = Loc.T("Shared.Cancel");
        DefaultButton = ContentDialogButton.Primary;
        Resources["ContentDialogMaxWidth"] = 600.0;

        name.Text = currentName;
        name.PlaceholderText = Loc.T("Lists", "ListEdit.NamePlaceholder");
        name.TextChanged += (_, _) => IsPrimaryButtonEnabled = name.Text.Trim().Length > 0;
        IsPrimaryButtonEnabled = currentName.Trim().Length > 0;

        foreach (var (symbol, glyph) in Icons.ListIcons)
        {
            icons.Items.Add(new GridViewItem
            {
                Tag = symbol,
                Width = 40,
                Height = 40,
                Content = new FontIcon { Glyph = glyph, FontSize = 18 },
            });
        }
        icons.SelectedItem = icons.Items.Cast<GridViewItem>().FirstOrDefault(item => (string)item.Tag == (currentIcon ?? "newspaper")) ?? icons.Items[0];

        if (feedIds != null) members.UnionWith(feedIds);
        foreach (var feed in feeds.OrderBy(feed => feed.Title, StringComparer.CurrentCultureIgnoreCase))
        {
            var check = new CheckBox { IsChecked = members.Contains(feed.Id) };
            var label = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
            label.Children.Add(new Border { Width = 16, Height = 16, CornerRadius = new CornerRadius(3), Child = new Image { Source = FeedIcons.For(feed), Stretch = Stretch.UniformToFill } });
            label.Children.Add(new TextBlock { Text = feed.Title, TextTrimming = TextTrimming.CharacterEllipsis });
            check.Content = label;
            var id = feed.Id;
            check.Click += (_, _) =>
            {
                if (check.IsChecked == true) members.Add(id);
                else members.Remove(id);
            };
            feedRows.Children.Add(check);
        }

        var page = Forms.Page();
        page.Width = 520;
        page.Children.Add(Forms.Section(null, [name]));
        page.Children.Add(Forms.Section(Loc.T("Lists", "ListEdit.Icon"), [icons]));
        page.Children.Add(Forms.Section(Loc.T("Lists", "ListEdit.Feeds"),
            feedRows.Children.Count > 0 ? [feedRows] : [Forms.Note(Loc.T("Lists", "ListEdit.Feeds.Empty"))]));
        Content = new ScrollViewer { Content = page, MaxHeight = 520, Padding = new Thickness(0, 0, 14, 0) };

        PrimaryButtonClick += async (_, e) =>
        {
            var deferral = e.GetDeferral();
            var request = new JsonObject
            {
                ["name"] = name.Text,
                ["icon"] = (icons.SelectedItem as GridViewItem)?.Tag as string ?? "newspaper",
                ["feedIDs"] = new JsonArray(members.Select(id => (JsonNode)id).ToArray()),
            };
            if (listId is { } id) request["id"] = id;
            var result = await engine.Call("saveList", request);
            Saved = result.Ok;
            if (!result.Ok) e.Cancel = true;
            deferral.Complete();
        };
        Opened += (_, _) => name.Focus(FocusState.Programmatic);
    }
}
