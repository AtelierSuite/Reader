using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Reader.Engine;

namespace Reader;

/// New Folder and Edit Folder: a name and an icon, as the Mac's folder sheet has.
public sealed class BookmarkFolderDialog : ContentDialog
{
    readonly TextBox name = new();
    readonly GridView icons = new() { SelectionMode = ListViewSelectionMode.Single, MaxHeight = 150 };

    public bool Saved { get; private set; }

    public BookmarkFolderDialog(EngineClient engine, long? folderId = null, string currentName = "", string? currentIcon = null)
    {
        Title = Loc.T("Articles", folderId == null ? "FolderEdit.Title.New" : "FolderEdit.Title.Edit");
        PrimaryButtonText = Loc.T("Shared.Done");
        CloseButtonText = Loc.T("Shared.Cancel");
        DefaultButton = ContentDialogButton.Primary;
        Resources["ContentDialogMaxWidth"] = 600.0;

        name.Text = currentName;
        name.PlaceholderText = Loc.T("Articles", "FolderEdit.NamePlaceholder");
        name.TextChanged += (_, _) => IsPrimaryButtonEnabled = name.Text.Trim().Length > 0;
        IsPrimaryButtonEnabled = currentName.Trim().Length > 0;

        foreach (var (symbol, glyph) in Icons.ListIcons)
        {
            icons.Items.Add(new GridViewItem { Tag = symbol, Width = 40, Height = 40, Content = new FontIcon { Glyph = glyph, FontSize = 18 } });
        }
        icons.SelectedItem = icons.Items.Cast<GridViewItem>().FirstOrDefault(item => (string)item.Tag == (currentIcon ?? "book.closed")) ?? icons.Items[0];

        var page = Forms.Page();
        page.Width = 520;
        page.Children.Add(Forms.Section(null, [name]));
        page.Children.Add(Forms.Section(Loc.T("Articles", "FolderEdit.Icon"), [icons]));
        Content = page;

        PrimaryButtonClick += async (_, e) =>
        {
            var deferral = e.GetDeferral();
            var request = new JsonObject
            {
                ["name"] = name.Text,
                ["icon"] = (icons.SelectedItem as GridViewItem)?.Tag as string ?? "book.closed",
            };
            if (folderId is { } id) request["id"] = id;
            var result = await engine.Call("saveBookmarkFolder", request);
            Saved = result.Ok;
            if (!result.Ok) e.Cancel = true;
            deferral.Complete();
        };
        Opened += (_, _) => name.Focus(FocusState.Programmatic);
    }
}

/// Bookmark Details: a custom title and the bookmark's tags.
public sealed class BookmarkDetailsDialog : ContentDialog
{
    readonly TextBox title = new() { TextWrapping = TextWrapping.Wrap, AcceptsReturn = false };
    readonly TextBlock titleNote = Forms.Note("");
    readonly Button restore = new() { Content = Loc.T("Articles", "BookmarkDetail.RestoreTitle") };
    readonly List<string> tags = new();
    string originalTitle = "";

    public bool Saved { get; private set; }

    BookmarkDetailsDialog() { }

    public static async Task<BookmarkDetailsDialog?> Load(EngineClient engine, long articleId)
    {
        var result = await engine.Call("bookmarkDetails", new JsonObject { ["id"] = articleId });
        if (!result.Ok) return null;
        var dialog = new BookmarkDetailsDialog();
        dialog.Build(engine, articleId, result.Result);
        return dialog;
    }

    void Build(EngineClient engine, long articleId, JsonElement details)
    {
        Title = Loc.T("Articles", "BookmarkDetail.Title");
        PrimaryButtonText = Loc.T("Shared.Done");
        CloseButtonText = Loc.T("Shared.Cancel");
        DefaultButton = ContentDialogButton.Primary;
        Resources["ContentDialogMaxWidth"] = 600.0;

        originalTitle = details.GetProperty("originalTitle").GetString() ?? "";
        title.Text = details.GetProperty("title").GetString() ?? "";
        title.PlaceholderText = Loc.T("Articles", "BookmarkDetail.TitlePlaceholder");
        title.TextChanged += (_, _) => UpdateTitleState();
        restore.Click += (_, _) => title.Text = originalTitle;
        tags.AddRange(details.GetProperty("tags").EnumerateArray().Select(tag => tag.GetProperty("name").GetString() ?? ""));
        var allTags = details.GetProperty("allTags").EnumerateArray().Select(tag => tag.GetString() ?? "").ToList();
        UpdateTitleState();

        var page = Forms.Page();
        page.Width = 520;
        page.Children.Add(Forms.Section(Loc.T("Articles", "BookmarkDetail.TitleHeader"), [title, restore, titleNote]));
        page.Children.Add(Forms.WordList(Loc.T("Articles", "BookmarkDetail.Tags.Header"), Loc.T("Articles", "BookmarkDetail.Tags.Add"),
            Loc.T("Feeds", "FeedRules.Add"), null, tags, _ => { }, allTags));
        Content = new ScrollViewer { Content = page, MaxHeight = 520, Padding = new Thickness(0, 0, 14, 0) };

        PrimaryButtonClick += async (_, e) =>
        {
            var deferral = e.GetDeferral();
            var result = await engine.Call("saveBookmarkDetails", new JsonObject
            {
                ["id"] = articleId,
                ["title"] = title.Text,
                ["tags"] = new JsonArray(tags.Select(tag => (JsonNode)tag!).ToArray()),
            });
            Saved = result.Ok;
            if (!result.Ok) e.Cancel = true;
            deferral.Complete();
        };
    }

    void UpdateTitleState()
    {
        var trimmed = title.Text.Trim();
        var renamed = trimmed.Length > 0 && trimmed != originalTitle;
        restore.Visibility = renamed ? Visibility.Visible : Visibility.Collapsed;
        titleNote.Text = renamed
            ? Loc.T("Articles", "BookmarkDetail.OriginalTitle.%@", originalTitle)
            : Loc.T("Articles", "BookmarkDetail.TitleFooter");
        IsPrimaryButtonEnabled = trimmed.Length > 0;
    }
}
