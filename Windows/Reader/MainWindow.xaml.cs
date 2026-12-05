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
    string location = "allContent";
    string pageTitle = "";
    ContentItem? openItem;
    bool unreadOnly;
    bool reloadPending;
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
        Sidebar.SelectionChanged += (_, e) =>
        {
            if (e.AddedItems.FirstOrDefault() is SidebarItem { IsGroup: false } item) Navigate(item);
        };
        ContentList.ItemsSource = contentItems;
        ContentList.SelectionChanged += (_, _) =>
        {
            if (ContentList.SelectedItem is ContentItem item) _ = Open(item);
        };
        ContentList.ContextRequested += OnContentContextRequested;
        Sidebar.ContextRequested += OnSidebarContextRequested;

        TitleBarArea.SizeChanged += (_, _) => PlaceTitle();
        TitleStack.SizeChanged += (_, _) => PlaceTitle();
        BuildMenus();
        LabelToolbar();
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
        SelectLocation("allContent");
        await LoadContent();
        if (openPath != null && File.Exists(openPath)) await ImportOPML(openPath);
    }

    // MARK: - Sidebar

    async Task LoadSidebar()
    {
        var result = await engine.Call("sidebar");
        if (!result.Ok) return;
        var root = result.Result;
        feeds = root.GetProperty("feeds").EnumerateArray().Select(Feed.Parse).ToDictionary(feed => feed.Id);
        var expanded = sidebarItems.SelectMany(item => item.Children.Prepend(item))
            .Where(item => !item.IsExpanded).Select(item => item.Location).ToHashSet();

        var items = new List<SidebarItem>
        {
            new() { Location = "allContent", Title = Loc.T("Browser", "Location.AllContent"), Glyph = "", Unread = root.GetProperty("unread").GetInt32() },
            new() { Location = "bookmarks", Title = Loc.T("Browser", "Location.Bookmarks"), Glyph = "" },
        };
        var lists = root.GetProperty("lists").EnumerateArray().ToList();
        if (lists.Count > 0)
        {
            var group = new SidebarItem { Location = "group:lists", Title = Loc.T("Tabs.Lists"), IsGroup = true };
            foreach (var list in lists)
            {
                var feedIds = list.GetProperty("feedIDs").EnumerateArray().Select(id => id.GetInt64());
                group.Children.Add(new SidebarItem
                {
                    Location = $"list:{list.GetProperty("id").GetInt64()}",
                    Title = list.GetProperty("name").GetString() ?? "",
                    Glyph = "",
                    Unread = feedIds.Sum(id => feeds.TryGetValue(id, out var feed) && !feed.Muted ? feed.Unread : 0),
                });
            }
            items.Add(group);
        }
        var sections = root.GetProperty("sections").EnumerateArray().Select(section => section.GetString()!).ToList();
        if (sections.Count > 0)
        {
            var following = new SidebarItem { Location = "group:following", Title = Loc.T("Feeds", "Sidebar.Following"), IsGroup = true };
            foreach (var section in SectionOrder(sections))
            {
                var sectionFeeds = feeds.Values.Where(feed => feed.Section == section)
                    .OrderBy(feed => feed.Title, StringComparer.CurrentCultureIgnoreCase).ToList();
                var node = new SidebarItem
                {
                    Location = $"section:{section}",
                    Title = SectionTitle(section),
                    Glyph = SectionGlyph(section),
                    Unread = sectionFeeds.Where(feed => !feed.Muted).Sum(feed => feed.Unread),
                    IsExpanded = !expanded.Contains($"section:{section}") && sectionFeeds.Count <= 30,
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
        sidebarItems.Clear();
        foreach (var item in items) sidebarItems.Add(item);
        SelectLocation(location);
    }

    static IEnumerable<string> SectionOrder(List<string> sections)
    {
        var pinned = new[] { "feeds", "podcasts" }.Where(sections.Contains);
        return pinned.Concat(sections.Except(pinned).OrderBy(SectionTitle, StringComparer.CurrentCultureIgnoreCase));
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

    static string SectionGlyph(string section) => section switch
    {
        "feeds" => "",
        "podcasts" => "",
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
        location = item.Location;
        pageTitle = item.Title;
        PageTitle.Text = item.Title;
        _ = LoadContent();
    }

    // MARK: - Content list

    async Task LoadContent(bool keepSelection = false)
    {
        var generation = ++listGeneration;
        LoadingBar.Visibility = keepSelection ? Visibility.Collapsed : Visibility.Visible;
        var result = await engine.Job("articles", new JsonObject { ["location"] = location, ["unreadOnly"] = unreadOnly });
        if (generation != listGeneration) return;
        LoadingBar.Visibility = Visibility.Collapsed;
        if (!result.Ok) return;
        var selectedId = keepSelection ? openItem?.Id : null;
        var items = result.Result.EnumerateArray().Select(e => ContentItem.Parse(e, feeds)).ToList();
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
                ContentList.SelectedItem = selected;
                openItem = selected;
            }
        }
        EmptyState.Visibility = contentItems.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        EmptyText.Text = Loc.T("Articles", "Empty.Title");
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

    async Task Open(ContentItem item)
    {
        var generation = ++readerGeneration;
        openItem = item;
        ReaderEmpty.Visibility = Visibility.Collapsed;
        ReaderToolbar.Visibility = Visibility.Visible;
        UpdateReaderToolbar();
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
        var blocks = ContentRenderer.Blocks(result.Result.GetProperty("blocks"), OpenLink).ToList();
        if (blocks.Count == 0) blocks.Add(ContentRenderer.LinkCard("\uE774", Loc.T("Articles", "Article.OpenInBrowser"), item.Url, OpenLink));
        foreach (var element in blocks) ReaderContent.Children.Add(element);
    }

    UIElement Header(ContentItem item)
    {
        var header = new StackPanel { Spacing = 8, Margin = new Thickness(0, 8, 0, 8) };
        var source = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        source.Children.Add(new Border { Width = 18, Height = 18, CornerRadius = new CornerRadius(4), Child = new Image { Source = item.FeedIcon, Stretch = Stretch.UniformToFill } });
        source.Children.Add(new TextBlock { Text = item.FeedTitle, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"], VerticalAlignment = VerticalAlignment.Center });
        header.Children.Add(source);
        header.Children.Add(new TextBlock { Text = item.Title, Style = (Style)Application.Current.Resources["TitleTextBlockStyle"], TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true });
        var byline = string.Join(" · ", new[] { item.Author, item.Published is { } date ? Dates.Long(date) : null }.Where(part => !string.IsNullOrEmpty(part)));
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

    void OnToggleUnread(object sender, RoutedEventArgs e)
    {
        unreadOnly = UnreadButton.IsChecked == true;
        _ = LoadContent();
    }

    async void OnMarkAllRead(object sender, RoutedEventArgs e)
    {
        await engine.Call("markAllRead", new JsonObject { ["location"] = LocationForCommands });
        foreach (var item in contentItems) item.Read = true;
    }

    async void OnRefresh(object sender, RoutedEventArgs e)
    {
        RefreshButton.IsEnabled = false;
        RefreshIcon.Visibility = Visibility.Collapsed;
        RefreshRing.Visibility = Visibility.Visible;
        RefreshRing.IsActive = true;
        RefreshRing.IsIndeterminate = true;
        await engine.Job("refresh", new JsonObject { ["location"] = LocationForCommands });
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

    string LocationForCommands => location.StartsWith("group:") ? "allContent" : location;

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
        package.SetText(openItem.Url);
        Clipboard.SetContent(package);
    }

    void OnOpenInBrowser(object sender, RoutedEventArgs e)
    {
        if (openItem != null) OpenLink(openItem.Url);
    }

    async void OnAddFeed(object sender, RoutedEventArgs e)
    {
        var dialog = new AddFeedDialog(engine) { XamlRoot = Root.XamlRoot, RequestedTheme = Root.ActualTheme };
        await dialog.ShowAsync();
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
        file.Items.Add(new MenuFlyoutSeparator());
        file.Items.Add(Item(Loc.T("DataManagement", "ImportOPML") + "…", () => _ = PickOPML(), ""));
        file.Items.Add(Item(Loc.T("DataManagement", "ExportOPML") + "…", () => _ = ExportOPML(), ""));
        file.Items.Add(new MenuFlyoutSeparator());
        file.Items.Add(Item(Loc.T("Mac", "Menu.Close"), Close, null, VirtualKey.W));

        var edit = new MenuBarItem { Title = Loc.T("Mac", "Menu.Edit") };
        edit.Items.Add(Item(Loc.T("Articles", "Article.CopyLink"), () => OnCopyLink(this, new RoutedEventArgs()), ""));

        var view = new MenuBarItem { Title = Loc.T("Mac", "Menu.View") };
        view.Items.Add(Item(Loc.T("Mac", "Menu.ShowSidebar"), () => OnToggleSidebar(this, new RoutedEventArgs()), "", VirtualKey.S, VirtualKeyModifiers.Control | VirtualKeyModifiers.Menu));
        view.Items.Add(new MenuFlyoutSeparator());
        view.Items.Add(Item(Loc.T("Articles", "Scroll.Refresh"), () => OnRefresh(this, new RoutedEventArgs()), "", VirtualKey.R));
        view.Items.Add(Item(Loc.T("Articles", "MarkAllRead"), () => OnMarkAllRead(this, new RoutedEventArgs()), "", VirtualKey.K, VirtualKeyModifiers.Control | VirtualKeyModifiers.Shift));
        var appearance = new MenuFlyoutSubItem { Text = Loc.T("Settings", "Section.Appearance") };
        foreach (var (label, theme) in new[] { ("System", ElementTheme.Default), ("Light", ElementTheme.Light), ("Dark", ElementTheme.Dark) })
        {
            appearance.Items.Add(Item(label, () => Root.RequestedTheme = theme));
        }
        view.Items.Add(appearance);

        var go = new MenuBarItem { Title = Loc.T("Mac", "Menu.Go") };
        go.Items.Add(Item(Loc.T("Browser", "Location.AllContent"), () => SelectAndNavigate("allContent"), "", VirtualKey.Number1));
        go.Items.Add(Item(Loc.T("Browser", "Location.Bookmarks"), () => SelectAndNavigate("bookmarks"), "", VirtualKey.Number2));

        foreach (var item in new[] { file, edit, view, go }) Menu.Items.Add(item);
    }

    void SelectAndNavigate(string target)
    {
        SelectLocation(target);
        location = target;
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
        ShowContextMenu(menu, sender, e);
    }

    void OnSidebarContextRequested(UIElement sender, ContextRequestedEventArgs e)
    {
        if ((e.OriginalSource as FrameworkElement)?.DataContext is not SidebarItem item || item.IsGroup) return;
        var menu = new MenuFlyout();
        menu.Items.Add(Item(Loc.T("Articles", "MarkAllRead"), () => _ = engine.Call("markAllRead", new JsonObject { ["location"] = item.Location }), ""));
        menu.Items.Add(Item(Loc.T("Articles", "Scroll.Refresh"), () => _ = engine.Job("refresh", new JsonObject { ["location"] = item.Location }), ""));
        if (item.Feed is { } feed)
        {
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(Item(Loc.T("Articles", "Article.OpenInBrowser"), () => OpenLink(feed.SiteUrl), ""));
            menu.Items.Add(Item(Loc.T("Articles", "Article.CopyLink"), () =>
            {
                var package = new DataPackage();
                package.SetText(feed.Url);
                Clipboard.SetContent(package);
            }, ""));
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(Item(Loc.T("Feeds", "FeedMenu.Unfollow"), () => _ = Unfollow(feed), ""));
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
        Label(UnreadButton, Loc.T("Articles", "Bookmarks.Group.Unread"));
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
        var fits = centred >= menusEnd + 12 && centred + TitleStack.ActualWidth <= TitleBarArea.ActualWidth - 152;
        Grid.SetColumn(TitleStack, fits ? 0 : 2);
        Grid.SetColumnSpan(TitleStack, fits ? 4 : 1);
    }

    async Task ShowMessage(string message)
    {
        var dialog = new ContentDialog { XamlRoot = Root.XamlRoot, Title = "Reader", Content = message, CloseButtonText = "OK" };
        await dialog.ShowAsync();
    }
}
