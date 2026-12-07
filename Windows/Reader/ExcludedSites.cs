using System.Text.Json;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace Reader;

/// Sites whose content and links open in the default browser instead of the viewer, stored
/// under the same key and with the same defaults as on iOS and the Mac.
public static class ExcludedSites
{
    public const string StorageKey = "Reading.ExcludedSites";

    public static readonly string[] DefaultDomains =
    [
        "apps.apple.com", "itunes.apple.com", "music.apple.com", "podcasts.apple.com", "books.apple.com",
        "tv.apple.com", "maps.apple.com", "testflight.apple.com", "facetime.apple.com", "apple.news",
        "apple.co", "icloud.com",
    ];

    public static List<string> Domains(JsonElement stored) =>
        stored.ValueKind == JsonValueKind.Array
            ? stored.EnumerateArray().Where(domain => domain.ValueKind == JsonValueKind.String).Select(domain => domain.GetString()!).ToList()
            : DefaultDomains.ToList();

    public static bool Contains(IEnumerable<string> domains, string? url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)) return false;
        var host = uri.Host.ToLowerInvariant();
        return host.Length > 0 && domains.Any(domain => host == domain || host.EndsWith("." + domain));
    }

    public static string? NormalizedDomain(string input)
    {
        var trimmed = input.Trim().ToLowerInvariant();
        if (trimmed.Length == 0) return null;
        var withScheme = trimmed.Contains("://") ? trimmed : "https://" + trimmed;
        if (!Uri.TryCreate(withScheme, UriKind.Absolute, out var uri) || !uri.Host.Contains('.')) return null;
        return uri.Host.StartsWith("www.") ? uri.Host[4..] : uri.Host;
    }
}

/// The Excluded Sites page inside Settings: the list, a field to add a site and Restore Defaults.
public sealed class ExcludedSitesEditor(JsonElement stored)
{
    readonly List<string> domains = ExcludedSites.Domains(stored);

    static string S(string key) => Loc.T("Settings", key);

    public UIElement Page(Action<List<string>?> changed, Func<Task> done)
    {
        var page = Forms.Page();
        var back = new Button { Content = new FontIcon { Glyph = "", FontSize = 14 }, Padding = new Thickness(8, 6, 8, 6) };
        back.Click += async (_, _) => await done();
        var header = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        header.Children.Add(back);
        header.Children.Add(new TextBlock { Text = S("ExcludedSites"), Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"], VerticalAlignment = VerticalAlignment.Center });
        page.Children.Add(header);

        var list = new StackPanel();
        void Render()
        {
            list.Children.Clear();
            list.Children.Add(Forms.WordList(S("ExcludedSites"), S("ExcludedSites.Placeholder"), S("ExcludedSites.Confirm"), S("ExcludedSites.Footer"), domains, words =>
            {
                var normalized = words.Select(word => ExcludedSites.NormalizedDomain(word) ?? word).Distinct().ToList();
                if (!normalized.SequenceEqual(words))
                {
                    domains.Clear();
                    domains.AddRange(normalized);
                    Render();
                }
                changed(domains.ToList());
            }));
        }
        Render();
        page.Children.Add(list);

        var restore = new Button { Content = S("ExcludedSites.RestoreDefaults") };
        restore.Click += (_, _) =>
        {
            domains.Clear();
            domains.AddRange(ExcludedSites.DefaultDomains);
            changed(null);
            Render();
        };
        page.Children.Add(restore);
        return page;
    }
}
