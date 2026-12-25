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
    public bool Notifies;
    public int Unread;
    public string? OpenMode;
    public bool NeedsIconLookup;
    public string IconKey = "";
    public bool FediverseIcon;
    public string? RefreshError;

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
        Notifies = e.TryGetProperty("notifies", out var notifies) && notifies.ValueKind == JsonValueKind.True,
        Unread = e.GetProperty("unread").GetInt32(),
        OpenMode = Json.String(e, "openMode"),
        NeedsIconLookup = e.TryGetProperty("needsIconLookup", out var lookup) && lookup.ValueKind == JsonValueKind.True,
        IconKey = Json.String(e, "iconKey") ?? "",
        FediverseIcon = e.TryGetProperty("fediverseIcon", out var fediverse) && fediverse.ValueKind == JsonValueKind.True,
        RefreshError = Json.String(e, "refreshError"),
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
        if (string.IsNullOrEmpty(address) && feed.FediverseIcon) return Fediverse();
        if (string.IsNullOrEmpty(address) && !string.IsNullOrEmpty(feed.Domain)) address = $"https://{feed.Domain}/favicon.ico";
        return Icon(address);
    }

    static SvgImageSource? fediverse;

    static ImageSource Fediverse()
    {
        if (fediverse != null) return fediverse;
        fediverse = new SvgImageSource { RasterizePixelWidth = 64, RasterizePixelHeight = 64 };
        _ = ProviderSymbols.LoadSvg(fediverse, Path.Combine(AppContext.BaseDirectory, "Assets", "Fediverse.svg"));
        return fediverse;
    }

    static readonly HttpClient http = new();

    // Some icon hosts send no Content-Type, which BitmapImage won't decode from a URI, so icons are fetched here.
    static ImageSource? Icon(string? address)
    {
        if (string.IsNullOrEmpty(address) || !Uri.TryCreate(address, UriKind.Absolute, out var uri)) return null;
        var key = $"icon:{address}";
        if (cache.TryGetValue(key, out var image)) return image;
        image = new BitmapImage { DecodePixelWidth = 64, DecodePixelType = DecodePixelType.Logical };
        cache[key] = image;
        _ = Load(image, uri);
        return image;
    }

    static async Task Load(BitmapImage image, Uri uri)
    {
        try
        {
            var bytes = await http.GetByteArrayAsync(uri);
            using var stream = new Windows.Storage.Streams.InMemoryRandomAccessStream();
            using (var writer = new Windows.Storage.Streams.DataWriter(stream.GetOutputStreamAt(0)))
            {
                writer.WriteBytes(bytes);
                await writer.StoreAsync();
                await writer.FlushAsync();
                writer.DetachStream();
            }
            stream.Seek(0);
            await image.SetSourceAsync(stream);
        }
        catch
        {
        }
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
    public string? Section { get; init; }
    public bool IsGroup { get; init; }
    public ObservableCollection<SidebarItem> Children { get; } = new();
    public bool IsExpanded { get; set; } = true;
    public Feed? Feed;
    public long? ListId;
    public string ListIcon = "";
    public long[] ListFeedIds = [];
    public long? FolderId;
    public string FolderIcon = "";
    public long? TagId;
    int unread;

    public int Unread
    {
        get => unread;
        set { unread = value; Notify(nameof(UnreadText)); }
    }

    public string UnreadText => unread > 0 ? unread.ToString("N0") : "";
    public Visibility GlyphVisibility => Icon == null && !IsGroup && !HasSymbol ? Visibility.Visible : Visibility.Collapsed;
    bool HasSymbol => Section != null && ProviderSymbols.Has(Section);
    // A fresh element per binding, since recycled TreeView containers can't share one.
    public UIElement? Symbol => HasSymbol ? ProviderSymbols.Icon(Section!, 16) : null;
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
    public bool IsYouTube;
    public string? AudioUrl;
    public string? EngagementText;
    public bool PortraitPoster;
    public string? FilmTitle;
    public string? FilmYear;
    public string? FilmBadges;
    public string? WatchedDate;
    bool read;
    public bool Bookmarked;

    public string Title { get; init; } = "";
    public string Summary { get; init; } = "";
    public string FeedTitle { get; init; } = "";
    public ImageSource? FeedIcon { get; init; }
    public ImageSource? Thumbnail => FeedIcons.Image(ImageUrl, 128);
    public ImageSource? LargeImage => FeedIcons.Image(ImageUrl, 640);
    public string DateText => Published is { } date ? Dates.Short(date) : "";
    public string TimeText => Published is { } date ? date.ToLocalTime().ToString("t") : "";
    public string PostAuthor => string.IsNullOrEmpty(Author) ? FeedTitle : Author;
    public string PostText
    {
        get
        {
            if (string.IsNullOrEmpty(Summary)) return Title;
            var lead = Title.TrimEnd('…', '.', ' ');
            return lead.Length > 0 && Summary.StartsWith(lead) ? Summary : $"{Title}\n{Summary}";
        }
    }

    double tileImageHeight = 140;
    public double TileImageHeight
    {
        get => tileImageHeight;
        set { tileImageHeight = value; Notify(); }
    }
    public Visibility TileTextVisibility { get; set; } = Visibility.Visible;

    public bool Read
    {
        get => read;
        set
        {
            read = value;
            Notify(nameof(UnreadVisibility));
            Notify(nameof(TitleOpacity));
            Notify(nameof(TitleWeight));
            Notify(nameof(DotBrush));
        }
    }

    public Visibility UnreadVisibility => read ? Visibility.Collapsed : Visibility.Visible;
    public double TitleOpacity => read ? 0.62 : 1;
    public Windows.UI.Text.FontWeight TitleWeight => read ? Microsoft.UI.Text.FontWeights.Normal : Microsoft.UI.Text.FontWeights.SemiBold;
    public Brush DotBrush => (Brush)Application.Current.Resources[read ? "ControlStrongFillColorDisabledBrush" : "AccentFillColorDefaultBrush"];
    public Visibility SummaryVisibility => string.IsNullOrEmpty(Summary) ? Visibility.Collapsed : Visibility.Visible;
    public Visibility EngagementVisibility => string.IsNullOrEmpty(EngagementText) ? Visibility.Collapsed : Visibility.Visible;
    public Visibility ThumbnailVisibility => string.IsNullOrEmpty(ImageUrl) ? Visibility.Collapsed : Visibility.Visible;
    public double ThumbnailWidth => PortraitPoster ? 48 : 64;
    public double ThumbnailHeight => PortraitPoster ? 72 : 64;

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
            IsYouTube = e.TryGetProperty("youTube", out var youTube) && youTube.ValueKind == JsonValueKind.True,
            AudioUrl = Json.String(e, "audioURL"),
            EngagementText = Json.String(e, "engagementText"),
            PortraitPoster = e.TryGetProperty("portraitPoster", out var portrait) && portrait.ValueKind == JsonValueKind.True,
            FilmTitle = Json.String(e, "filmTitle"),
            FilmYear = Json.String(e, "filmYear"),
            FilmBadges = Json.String(e, "filmBadges"),
            WatchedDate = Json.String(e, "watchedDate"),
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
