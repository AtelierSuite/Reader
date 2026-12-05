using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Text.Json;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;

namespace Reader;

public sealed class Feed
{
    public long Id;
    public string Title = "";
    public string Url = "";
    public string SiteUrl = "";
    public string Domain = "";
    public string? IconUrl;
    public string Section = "feeds";
    public bool Muted;
    public int Unread;

    public static Feed Parse(JsonElement e) => new()
    {
        Id = e.GetProperty("id").GetInt64(),
        Title = e.GetProperty("title").GetString() ?? "",
        Url = e.GetProperty("url").GetString() ?? "",
        SiteUrl = e.GetProperty("siteURL").GetString() ?? "",
        Domain = e.GetProperty("domain").GetString() ?? "",
        IconUrl = e.GetProperty("iconURL").ValueKind == JsonValueKind.String ? e.GetProperty("iconURL").GetString() : null,
        Section = e.GetProperty("section").GetString() ?? "feeds",
        Muted = e.GetProperty("muted").GetBoolean(),
        Unread = e.GetProperty("unread").GetInt32(),
    };
}

/// Feed icons, fetched once per address and shared by every row that shows them.
public static class FeedIcons
{
    static readonly Dictionary<string, BitmapImage> cache = new();

    public static ImageSource? For(Feed? feed)
    {
        if (feed == null) return null;
        var address = feed.IconUrl;
        if (string.IsNullOrEmpty(address) && !string.IsNullOrEmpty(feed.Domain)) address = $"https://{feed.Domain}/favicon.ico";
        return Image(address);
    }

    public static ImageSource? Image(string? address, int decodeWidth = 64)
    {
        if (string.IsNullOrEmpty(address) || !Uri.TryCreate(address, UriKind.Absolute, out var uri)) return null;
        var key = $"{decodeWidth}:{address}";
        if (cache.TryGetValue(key, out var image)) return image;
        image = new BitmapImage(uri) { DecodePixelWidth = decodeWidth, DecodePixelType = DecodePixelType.Logical };
        cache[key] = image;
        return image;
    }
}

public sealed class SidebarItem : INotifyPropertyChanged
{
    public string Location = "";
    public string Title { get; init; } = "";
    public string Glyph { get; init; } = "";
    public ImageSource? Icon { get; init; }
    public bool IsGroup { get; init; }
    public ObservableCollection<SidebarItem> Children { get; } = new();
    public bool IsExpanded { get; set; } = true;
    public Feed? Feed;
    int unread;

    public int Unread
    {
        get => unread;
        set { unread = value; Notify(nameof(UnreadText)); }
    }

    public string UnreadText => unread > 0 ? unread.ToString("N0") : "";
    public Visibility GlyphVisibility => Icon == null && !IsGroup ? Visibility.Visible : Visibility.Collapsed;
    public Visibility ImageVisibility => Icon != null ? Visibility.Visible : Visibility.Collapsed;
    public Windows.UI.Text.FontWeight TitleWeight => IsGroup ? Microsoft.UI.Text.FontWeights.SemiBold : Microsoft.UI.Text.FontWeights.Normal;
    public Brush TitleBrush => (Brush)Application.Current.Resources[IsGroup ? "TextFillColorSecondaryBrush" : "TextFillColorPrimaryBrush"];

    public event PropertyChangedEventHandler? PropertyChanged;
    void Notify([CallerMemberName] string? name = null) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}

public sealed class ContentItem : INotifyPropertyChanged
{
    public long Id;
    public long FeedId;
    public string Url = "";
    public string? Author;
    public DateTimeOffset? Published;
    public string? ImageUrl;
    bool read;
    public bool Bookmarked;

    public string Title { get; init; } = "";
    public string Summary { get; init; } = "";
    public string FeedTitle { get; init; } = "";
    public ImageSource? FeedIcon { get; init; }
    public ImageSource? Thumbnail => FeedIcons.Image(ImageUrl, 128);
    public string DateText => Published is { } date ? Dates.Short(date) : "";

    public bool Read
    {
        get => read;
        set
        {
            read = value;
            Notify(nameof(UnreadVisibility));
            Notify(nameof(TitleOpacity));
        }
    }

    public Visibility UnreadVisibility => read ? Visibility.Collapsed : Visibility.Visible;
    public double TitleOpacity => read ? 0.62 : 1;
    public Visibility SummaryVisibility => string.IsNullOrEmpty(Summary) ? Visibility.Collapsed : Visibility.Visible;
    public Visibility ThumbnailVisibility => string.IsNullOrEmpty(ImageUrl) ? Visibility.Collapsed : Visibility.Visible;

    public static ContentItem Parse(JsonElement e, IReadOnlyDictionary<long, Feed> feeds)
    {
        var feedId = e.GetProperty("feedID").GetInt64();
        feeds.TryGetValue(feedId, out var feed);
        return new ContentItem
        {
            Id = e.GetProperty("id").GetInt64(),
            FeedId = feedId,
            Title = e.GetProperty("title").GetString() ?? "",
            Url = e.GetProperty("url").GetString() ?? "",
            Author = Json.String(e, "author"),
            Summary = e.GetProperty("summary").GetString() ?? "",
            ImageUrl = Json.String(e, "imageURL"),
            Published = Json.String(e, "published") is { } date ? DateTimeOffset.Parse(date) : null,
            read = e.GetProperty("read").GetBoolean(),
            Bookmarked = e.GetProperty("bookmarked").GetBoolean(),
            FeedTitle = feed?.Title ?? "",
            FeedIcon = FeedIcons.For(feed),
        };
    }

    public event PropertyChangedEventHandler? PropertyChanged;
    void Notify([CallerMemberName] string? name = null) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}

public static class Json
{
    public static string? String(JsonElement e, string name) =>
        e.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;
}

public static class Dates
{
    public static string Short(DateTimeOffset date)
    {
        var local = date.ToLocalTime();
        var now = DateTimeOffset.Now;
        var elapsed = now - local;
        if (elapsed < TimeSpan.FromMinutes(1)) return Loc.Relative(0, "minute");
        if (elapsed < TimeSpan.FromHours(1)) return Loc.Relative((int)elapsed.TotalMinutes, "minute");
        if (elapsed < TimeSpan.FromDays(1)) return Loc.Relative((int)elapsed.TotalHours, "hour");
        if (local.Year == now.Year) return local.ToString("M");
        return local.ToString("d");
    }

    public static string Long(DateTimeOffset date) => date.ToLocalTime().ToString("f");
}
