using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace Reader;

/// Batching, Mark as Read on Scroll and Doomscrolling Mode, as the Mac's `ContentPresentation`
/// applies them: older content is revealed a batch at a time as the list nears its end.
public sealed partial class MainWindow
{
    const int LoadMoreDistance = 5;
    List<ContentItem> allItems = [];
    int loadedCount;
    DateTimeOffset loadedSince = DateTimeOffset.MinValue;
    int firstVisibleIndex;
    bool scrollHooked;

    bool Doomscrolling => Setting("Articles.DoomscrollingMode", false);

    string BatchingMode
    {
        get
        {
            if (Doomscrolling) return "items25";
            return settings.ValueKind == JsonValueKind.Object && settings.TryGetProperty("Articles.BatchingMode", out var mode)
                && mode.ValueKind == JsonValueKind.String ? mode.GetString()! : "items25";
        }
    }

    static int? BatchSize(string mode) => mode switch { "items25" => 25, "items50" => 50, "items100" => 100, _ => null };
    static int? ChunkDays(string mode) => mode switch { "day1" => 1, "day3" => 3, "week1" => 7, _ => null };

    void BeginBatches(List<ContentItem> items)
    {
        var mode = BatchingMode;
        loadedCount = BatchSize(mode) ?? 0;
        loadedSince = DateTimeOffset.MinValue;
        firstVisibleIndex = 0;
        if (ChunkDays(mode) is { } days)
        {
            var now = DateTimeOffset.Now;
            var latest = items.Where(item => item.Published != null).Select(item => item.Published!.Value).DefaultIfEmpty(now).Max();
            var anchor = latest < now ? latest.ToLocalTime() : now;
            loadedSince = new DateTimeOffset(anchor.Date, anchor.Offset).AddDays(-(days - 1));
        }
    }

    List<ContentItem> PresentBatches(List<ContentItem> items)
    {
        allItems = items;
        var mode = BatchingMode;
        if (BatchSize(mode) != null) return items.Take(loadedCount).ToList();
        if (ChunkDays(mode) != null)
        {
            var windowed = items.Where(item => (item.Published ?? DateTimeOffset.MinValue) >= loadedSince);
            return CanLoadMore() ? windowed.ToList() : windowed.Concat(items.Where(item => item.Published == null)).Distinct().ToList();
        }
        return items;
    }

    bool CanLoadMore() => NextBatch() != null;

    object? NextBatch()
    {
        var mode = BatchingMode;
        if (BatchSize(mode) is { } size)
        {
            return allItems.Count > loadedCount ? Math.Min(loadedCount + size, allItems.Count) : null;
        }
        if (ChunkDays(mode) is { } days)
        {
            var dates = allItems.Where(item => item.Published != null).Select(item => item.Published!.Value).OrderByDescending(date => date).ToList();
            var cursor = loadedSince;
            for (var iteration = 0; iteration < 730; iteration++)
            {
                var start = cursor.AddDays(-days);
                var older = dates.FirstOrDefault(date => date < cursor, DateTimeOffset.MinValue);
                if (older == DateTimeOffset.MinValue) return null;
                if (older >= start) return start;
                cursor = start;
            }
        }
        return null;
    }

    void LoadMoreIfAvailable()
    {
        switch (NextBatch())
        {
            case int count: loadedCount = count; break;
            case DateTimeOffset since: loadedSince = since; break;
            default: return;
        }
        var presented = PresentBatches(allItems);
        var shown = contentItems.Select(item => item.Id).ToHashSet();
        foreach (var item in presented.Where(item => !shown.Contains(item.Id))) contentItems.Add(item);
        if (IsGridStyle) LayOutTiles(contentItems.ToList());
    }

    void HookScrolling()
    {
        if (scrollHooked) return;
        foreach (ListViewBase list in new ListViewBase[] { ContentList, ContentGrid })
        {
            if (FindScrollViewer(list) is not { } viewer) continue;
            viewer.ViewChanged += (_, _) => OnListScrolled(list);
            scrollHooked = true;
        }
    }

    static ScrollViewer? FindScrollViewer(DependencyObject root)
    {
        for (var index = 0; index < VisualTreeHelper.GetChildrenCount(root); index++)
        {
            var child = VisualTreeHelper.GetChild(root, index);
            if (child is ScrollViewer viewer) return viewer;
            if (FindScrollViewer(child) is { } found) return found;
        }
        return null;
    }

    void OnListScrolled(ListViewBase list)
    {
        if (list.Visibility != Visibility.Visible) return;
        var (first, last) = list.ItemsPanelRoot switch
        {
            ItemsStackPanel panel => (panel.FirstVisibleIndex, panel.LastVisibleIndex),
            ItemsWrapGrid grid => (grid.FirstVisibleIndex, grid.LastVisibleIndex),
            _ => (-1, -1),
        };
        if (first < 0) return;
        MarkScrolledPast(first);
        if (last >= contentItems.Count - LoadMoreDistance) LoadMoreIfAvailable();
    }

    void MarkScrolledPast(int newFirst)
    {
        var previous = firstVisibleIndex;
        firstVisibleIndex = newFirst;
        if (Doomscrolling || !Setting("Display.ScrollMarkAsRead", false) || newFirst <= previous) return;
        for (var index = previous; index < Math.Min(newFirst, contentItems.Count); index++)
        {
            var item = contentItems[index];
            if (item.Read) continue;
            item.Read = true;
            _ = engine.Call("markRead", new JsonObject { ["id"] = item.Id, ["read"] = true, ["onScroll"] = true });
        }
    }
}
