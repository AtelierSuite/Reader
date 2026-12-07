using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Windows.Storage.Pickers;

namespace Reader;

/// Bookmark folders, tags and the Bookmarks pages' search, scope, sort and collection actions.
public sealed partial class MainWindow
{
    string bookmarkScope = "all";
    string bookmarkSort = "newest";
    Microsoft.UI.Dispatching.DispatcherQueueTimer? bookmarkSearchTimer;

    static bool IsBookmarksPage(string target) =>
        target == "bookmarks" || target.StartsWith("bookmarkFolder:") || target.StartsWith("bookmarkTag:");

    void SetUpBookmarkBar()
    {
        BookmarkSearch.PlaceholderText = Loc.T("Articles", "Bookmarks.Search.Prompt");
        Label(BookmarkMenuButton, Loc.T("Articles", "Bookmarks.Sort"));
        bookmarkSearchTimer = DispatcherQueue.CreateTimer();
        bookmarkSearchTimer.Interval = TimeSpan.FromMilliseconds(250);
        bookmarkSearchTimer.IsRepeating = false;
        bookmarkSearchTimer.Tick += (_, _) => _ = LoadContent(keepSelection: true);
        BookmarkSearch.TextChanged += (_, _) =>
        {
            bookmarkSearchTimer.Stop();
            bookmarkSearchTimer.Start();
        };
        var flyout = new MenuFlyout();
        flyout.Opening += (_, _) => FillBookmarkMenu(flyout);
        BookmarkMenuButton.Flyout = flyout;
    }

    void ShowBookmarkBar(bool visible) => BookmarkBar.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;

    void AddBookmarkOptions(JsonObject request)
    {
        if (!IsBookmarksPage(location)) return;
        request["bookmarkScope"] = location == "bookmarks" ? bookmarkScope : "all";
        request["bookmarkQuery"] = BookmarkSearch.Text;
    }

    void FillBookmarkMenu(MenuFlyout flyout)
    {
        flyout.Items.Clear();
        var onBookmarks = location == "bookmarks";
        if (onBookmarks)
        {
            flyout.Items.Add(new MenuFlyoutItem { Text = Loc.T("Articles", "Bookmarks.Scope"), IsEnabled = false });
            foreach (var (id, key) in new[] { ("all", "All"), ("unread", "Unread"), ("unsorted", "Unsorted") })
            {
                var item = new RadioMenuFlyoutItem { Text = Loc.T("Articles", $"Bookmarks.Group.{key}"), GroupName = "BookmarkScope", IsChecked = bookmarkScope == id };
                item.Click += (_, _) =>
                {
                    bookmarkScope = id;
                    _ = LoadContent();
                };
                flyout.Items.Add(item);
            }
            flyout.Items.Add(new MenuFlyoutSeparator());
        }
        flyout.Items.Add(new MenuFlyoutItem { Text = Loc.T("Articles", "Bookmarks.Sort"), IsEnabled = false });
        foreach (var (id, key) in new[] { ("newest", "Newest"), ("oldest", "Oldest"), ("title", "Title"), ("site", "Site") })
        {
            var item = new RadioMenuFlyoutItem { Text = Loc.T("Articles", $"Bookmarks.Sort.{key}"), GroupName = "BookmarkSort", IsChecked = bookmarkSort == id };
            item.Click += async (_, _) =>
            {
                bookmarkSort = id;
                await engine.Call("setBookmarkSort", new JsonObject { ["order"] = id });
                await LoadContent();
            };
            flyout.Items.Add(item);
        }
        flyout.Items.Add(new MenuFlyoutSeparator());
        var export = new MenuFlyoutSubItem { Text = Loc.T("Articles", "BookmarksExport.Title"), Icon = new FontIcon { Glyph = "" } };
        foreach (var (id, name, extension) in new[] { ("json", "JSON", ".json"), ("csv", "CSV", ".csv"), ("html", "HTML", ".html"), ("markdown", "Markdown", ".md") })
        {
            export.Items.Add(Item(name, () => _ = ExportBookmarks(id, name, extension)));
        }
        flyout.Items.Add(export);
        if (onBookmarks)
        {
            flyout.Items.Add(Item(Loc.T("Articles", "Bookmarks.DeleteAllRead"), () => _ = ConfirmRemovingReadBookmarks(), ""));
        }
    }

    async Task ExportBookmarks(string format, string name, string extension)
    {
        var result = await engine.Call("exportBookmarks", new JsonObject { ["format"] = format });
        if (result.Payload == null) return;
        var picker = new FileSavePicker { SuggestedFileName = "bookmarks" };
        WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
        picker.FileTypeChoices.Add(name, new List<string> { extension });
        var file = await picker.PickSaveFileAsync();
        if (file != null) await File.WriteAllBytesAsync(file.Path, result.Payload);
    }

    async Task ConfirmRemovingReadBookmarks()
    {
        var dialog = new ContentDialog
        {
            Title = Loc.T("Articles", "Bookmarks.DeleteAllRead"),
            Content = Loc.T("Articles", "Bookmarks.DeleteAllRead.Message"),
            PrimaryButtonText = Loc.T("Articles", "Bookmarks.DeleteAllRead.Confirm"),
            CloseButtonText = Loc.T("Shared.Cancel"),
            DefaultButton = ContentDialogButton.Close,
        };
        if (await Present(dialog) == ContentDialogResult.Primary) await engine.Call("removeReadBookmarks");
    }

    async Task EditBookmarkFolder(SidebarItem? folder)
    {
        var dialog = new BookmarkFolderDialog(engine, folder?.FolderId, folder?.Title ?? "", folder?.FolderIcon);
        await Present(dialog);
        if (dialog.Saved) await LoadSidebar();
    }

    async Task DeleteBookmarkFolder(SidebarItem folder)
    {
        var dialog = new ContentDialog
        {
            Title = Loc.T("Articles", "FolderMenu.Delete.Title"),
            Content = Loc.T("Articles", "FolderMenu.Delete.Message.%@", folder.Title),
            PrimaryButtonText = Loc.T("Articles", "FolderMenu.Delete.KeepBookmarks"),
            SecondaryButtonText = Loc.T("Articles", "FolderMenu.Delete.DeleteBookmarks"),
            CloseButtonText = Loc.T("Shared.Cancel"),
            DefaultButton = ContentDialogButton.Close,
        };
        var choice = await Present(dialog);
        if (choice is not (ContentDialogResult.Primary or ContentDialogResult.Secondary)) return;
        await engine.Call("deleteBookmarkFolder", new JsonObject { ["id"] = folder.FolderId, ["removeBookmarks"] = choice == ContentDialogResult.Secondary });
        await LeaveIfRemoved(folder.Location);
    }

    async Task RenameBookmarkTag(SidebarItem tag)
    {
        var field = new TextBox { Text = tag.Title, PlaceholderText = Loc.T("Articles", "TagRename.Placeholder"), Width = 320 };
        var dialog = new ContentDialog
        {
            Title = Loc.T("Articles", "TagMenu.Rename"),
            Content = field,
            PrimaryButtonText = Loc.T("Shared.Done"),
            CloseButtonText = Loc.T("Shared.Cancel"),
            DefaultButton = ContentDialogButton.Primary,
        };
        field.TextChanged += (_, _) => dialog.IsPrimaryButtonEnabled = field.Text.Trim().Length > 0;
        dialog.Opened += (_, _) => field.Focus(FocusState.Programmatic);
        if (await Present(dialog) != ContentDialogResult.Primary) return;
        await engine.Call("renameBookmarkTag", new JsonObject { ["id"] = tag.TagId, ["name"] = field.Text });
        await LoadSidebar();
        if (location == tag.Location)
        {
            pageTitle = field.Text.Trim();
            PageTitle.Text = pageTitle;
            TitleText.Text = pageTitle;
        }
    }

    async Task EditBookmarkDetails(ContentItem item)
    {
        var dialog = await BookmarkDetailsDialog.Load(engine, item.Id);
        if (dialog == null) return;
        await Present(dialog);
        if (dialog.Saved) await LoadContent(keepSelection: true);
    }

    async Task LeaveIfRemoved(string removed)
    {
        if (location == removed)
        {
            location = "bookmarks";
            SelectLocation(location);
        }
        await LoadSidebar();
        await LoadContent();
    }
}
