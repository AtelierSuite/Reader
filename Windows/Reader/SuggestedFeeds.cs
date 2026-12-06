using System.Globalization;
using System.Text.Json;

namespace Reader;

public sealed record SuggestedSite(string Title, string FeedUrl, bool StarterPack);

public sealed record SuggestedTopic(string Title, IReadOnlyList<SuggestedSite> Sites)
{
    public IReadOnlyList<SuggestedSite> StarterPackSites
    {
        get
        {
            var marked = Sites.Where(site => site.StarterPack).ToList();
            return marked.Count > 0 ? marked : Sites.Take(5).ToList();
        }
    }

    static readonly Dictionary<string, (string Key, string Glyph)> details = new()
    {
        ["Headlines"] = ("Headlines", ""),
        ["Technology"] = ("Technology", ""),
        ["Developer"] = ("Developer", ""),
        ["Science"] = ("Science", ""),
        ["Security"] = ("Security", ""),
        ["Gaming"] = ("Gaming", ""),
        ["Culture"] = ("Culture", ""),
        ["Economics"] = ("Economics", ""),
        ["Business"] = ("Business", ""),
        ["Sports"] = ("Sports", ""),
        ["Politics"] = ("Politics", ""),
        ["Weather"] = ("Weather", ""),
        ["System Status"] = ("SystemStatus", ""),
        ["Videos"] = ("Videos", ""),
        ["Podcasts"] = ("Podcasts", ""),
        ["Fediverse"] = ("Fediverse", ""),
    };

    public string LocalizedTitle => details.TryGetValue(Title, out var detail) ? Loc.T("Feeds", $"SuggestedFeeds.Topic.{detail.Key}") : Title;

    public string Glyph => details.TryGetValue(Title, out var detail) ? detail.Glyph : "";
}

/// The Apple apps' built-in feed collection: universal topics merged with the current region's.
public static class SuggestedFeeds
{
    public static IReadOnlyList<SuggestedTopic> TopicsForCurrentRegion()
    {
        JsonElement root;
        try
        {
            using var document = JsonDocument.Parse(File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, "SuggestedFeeds.json")));
            root = document.RootElement.Clone();
        }
        catch
        {
            return [];
        }
        var region = RegionInfo.CurrentRegion.TwoLetterISORegionName;
        var regions = root.GetProperty("feeds").EnumerateArray().ToList();
        var order = new List<string>();
        var sites = new Dictionary<string, List<SuggestedSite>>();
        foreach (var code in new[] { "universal", region })
        {
            var match = regions.FirstOrDefault(r => r.GetProperty("countryCode").GetString() == code);
            if (match.ValueKind != JsonValueKind.Object) continue;
            foreach (var topic in match.GetProperty("topics").EnumerateArray())
            {
                var title = topic.GetProperty("title").GetString() ?? "";
                if (!sites.TryGetValue(title, out var list))
                {
                    sites[title] = list = [];
                    order.Add(title);
                }
                list.AddRange(topic.GetProperty("sites").EnumerateArray().Select(site => new SuggestedSite(
                    site.GetProperty("title").GetString() ?? "",
                    site.GetProperty("feedUrl").GetString() ?? "",
                    site.TryGetProperty("starterPack", out var pack) && pack.ValueKind == JsonValueKind.True)));
            }
        }
        return order.Select(title => new SuggestedTopic(title, sites[title]
            .DistinctBy(site => site.FeedUrl)
            .OrderBy(site => site.Title, StringComparer.CurrentCultureIgnoreCase)
            .ToList())).ToList();
    }
}
