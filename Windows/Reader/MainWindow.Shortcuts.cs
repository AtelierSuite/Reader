using System.Text.Json.Nodes;
using Microsoft.UI.Input;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;
using Windows.UI.Core;

namespace Reader;

/// The Mac's single-key shortcuts for the content list: j and k move, m toggles read, s toggles the
/// bookmark and o opens the content in the browser.
public sealed partial class MainWindow
{
    void SetUpShortcuts()
    {
        ContentList.PreviewKeyDown += OnContentKeyDown;
        ContentGrid.PreviewKeyDown += OnContentKeyDown;
        ReaderScroll.PreviewKeyDown += OnContentKeyDown;
    }

    static bool IsModifierDown(VirtualKey key) =>
        InputKeyboardSource.GetKeyStateForCurrentThread(key).HasFlag(CoreVirtualKeyStates.Down);

    void OnContentKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.OriginalSource is TextBox or RichEditBox or PasswordBox or AutoSuggestBox) return;
        if (IsModifierDown(VirtualKey.Control) || IsModifierDown(VirtualKey.Menu) || IsModifierDown(VirtualKey.Shift)) return;
        var handled = true;
        switch (e.Key)
        {
            case VirtualKey.J: SelectContent(1); break;
            case VirtualKey.K: SelectContent(-1); break;
            case VirtualKey.M: if (SelectedContent is { } readItem) _ = ToggleRead(readItem); break;
            case VirtualKey.S: if (SelectedContent is { } bookmarkItem) _ = ToggleBookmark(bookmarkItem); break;
            case VirtualKey.O: if (SelectedContent is { } browserItem) OpenLink(browserItem.Url); break;
            default: handled = false; break;
        }
        e.Handled = handled;
    }

    ContentItem? SelectedContent => (ContentGrid.Visibility == Microsoft.UI.Xaml.Visibility.Visible
        ? ContentGrid.SelectedItem : ContentList.SelectedItem) as ContentItem ?? openItem;

    void SelectContent(int offset)
    {
        if (contentItems.Count == 0) return;
        ListViewBase list = ContentGrid.Visibility == Microsoft.UI.Xaml.Visibility.Visible ? ContentGrid : ContentList;
        var current = list.SelectedIndex;
        var next = current < 0 ? 0 : Math.Clamp(current + offset, 0, contentItems.Count - 1);
        if (next == current) return;
        list.SelectedIndex = next;
        list.ScrollIntoView(contentItems[next]);
    }

    async Task ToggleRead(ContentItem item)
    {
        item.Read = !item.Read;
        if (item == openItem) UpdateReaderToolbar();
        await engine.Call("markRead", new JsonObject { ["id"] = item.Id, ["read"] = item.Read });
    }

    async Task ToggleBookmark(ContentItem item)
    {
        item.Bookmarked = !item.Bookmarked;
        if (item == openItem) UpdateReaderToolbar();
        await engine.Call("toggleBookmark", new JsonObject { ["id"] = item.Id });
    }
}
