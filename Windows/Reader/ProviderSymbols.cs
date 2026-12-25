using System.Globalization;
using System.Xml.Linq;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Shapes;
using Windows.UI;

namespace Reader;

/// The Apple apps' provider.* symbols, drawn from their SF Symbol templates in the provider's colours.
public static class ProviderSymbols
{
    sealed record Layer(string Data, bool Secondary);
    sealed record Symbol(List<Layer> Layers, double Width);

    static readonly Dictionary<string, Symbol?> symbols = new();

    static string? Name(string section) => section switch
    {
        "feeds" or "podcasts" or "mail" => null,
        "hackerNews" => "provider.hackernews",
        "appStore" => "provider.appstore",
        "playStore" => "provider.playstore",
        _ => $"provider.{section}",
    };

    public static bool Has(string section) => Name(section) is { } name && File.Exists(FilePath(name));

    static string FilePath(string name) => System.IO.Path.Combine(AppContext.BaseDirectory, "Providers", $"{name}.svg");

    // Symbol templates place the Regular glyph on a baseline with margins; centring on the cap height
    // keeps every provider on the same grid, as SF Symbols does at a given point size.
    const double Baseline = 696, CapMiddle = 660.77, Box = 100;

    static Symbol? Load(string name)
    {
        if (symbols.TryGetValue(name, out var cached)) return cached;
        Symbol? symbol = null;
        try
        {
            var svg = XDocument.Load(FilePath(name));
            var all = svg.Descendants().ToList();
            var group = all.FirstOrDefault(e => (string?)e.Attribute("id") == "Regular-S");
            double Margin(string id) => double.Parse((string)all.First(e => (string?)e.Attribute("id") == id).Attribute("x1")!, CultureInfo.InvariantCulture);
            if (group != null)
            {
                var layers = group.Elements().Where(e => e.Name.LocalName == "path").Select(path => new Layer(
                    (string)path.Attribute("d")!,
                    ((string?)path.Attribute("class") ?? "").Contains("hierarchical-1:secondary"))).ToList();
                symbol = new Symbol(layers, Margin("right-margin-Regular-S") - Margin("left-margin-Regular-S"));
            }
        }
        catch
        {
        }
        symbols[name] = symbol;
        return symbol;
    }

    public static FrameworkElement? Icon(string section, double size)
    {
        if (Name(section) is not { } name) return null;
        if (section == "playStore") return Multicolor(name, size);
        if (Load(name) is not { } symbol) return null;
        var width = Math.Max(symbol.Width, Box);
        var canvas = new Canvas { Width = width, Height = Box };
        var primary = Style(section);
        var secondary = Tint(section) != null ? new SolidColorBrush(Microsoft.UI.Colors.White) : primary;
        foreach (var layer in symbol.Layers)
        {
            var path = new Microsoft.UI.Xaml.Shapes.Path
            {
                Data = (Geometry)XamlBindingHelper.ConvertValue(typeof(Geometry), layer.Data),
                Fill = layer.Secondary ? secondary : primary,
            };
            Canvas.SetLeft(path, (width - symbol.Width) / 2);
            Canvas.SetTop(path, Box / 2 + Baseline - CapMiddle);
            canvas.Children.Add(path);
        }
        return new Viewbox { Width = size, Height = size, Child = canvas, IsHitTestVisible = false };
    }

    static FrameworkElement Multicolor(string name, double size)
    {
        var source = new SvgImageSource { RasterizePixelWidth = size * 2, RasterizePixelHeight = size * 2 };
        _ = LoadSvg(source, FilePath(name));
        return new Image { Source = source, Width = size * 0.92, Height = size * 0.92, IsHitTestVisible = false };
    }

    public static async Task LoadSvg(SvgImageSource source, string file)
    {
        try
        {
            var bytes = await File.ReadAllBytesAsync(file);
            using var stream = new Windows.Storage.Streams.InMemoryRandomAccessStream();
            using (var writer = new Windows.Storage.Streams.DataWriter(stream.GetOutputStreamAt(0)))
            {
                writer.WriteBytes(bytes);
                await writer.StoreAsync();
                writer.DetachStream();
            }
            stream.Seek(0);
            await source.SetSourceAsync(stream);
        }
        catch
        {
        }
    }

    static bool Dark => Application.Current.RequestedTheme == ApplicationTheme.Dark;

    static Color Rgb(double r, double g, double b) => Color.FromArgb(255, (byte)Math.Round(r * 255), (byte)Math.Round(g * 255), (byte)Math.Round(b * 255));

    /// FeedSection.providerTint; nil means the default text colour.
    public static Color? Tint(string section) => section switch
    {
        "bluesky" => Rgb(0.07, 0.52, 1.0),
        "fediverse" => Rgb(0.55, 0.29, 0.88),
        "instagram" => Rgb(0.84, 0.16, 0.46),
        "reddit" => Rgb(1.0, 0.27, 0.0),
        "substack" => Rgb(1.0, 0.40, 0.10),
        "vimeo" => Rgb(0.10, 0.72, 0.92),
        "youtube" => Rgb(1.0, 0.0, 0.0),
        "dlsite" => Dark ? Rgb(0.36, 0.50, 0.84) : Rgb(0.02, 0.16, 0.51),
        "hackerNews" => Rgb(1.0, 0.40, 0.0),
        "netflix" => Rgb(0.90, 0.04, 0.08),
        "pixiv" => Rgb(0.0, 0.59, 0.98),
        "qiita" => Rgb(0.33, 0.77, 0.0),
        "telegram" => Rgb(0.15, 0.65, 0.89),
        "tumblr" => Dark ? Rgb(0.49, 0.58, 0.72) : Rgb(0.21, 0.27, 0.36),
        "zenn" => Rgb(0.24, 0.66, 1.0),
        "appStore" => Rgb(0.07, 0.56, 0.98),
        _ => null,
    };

    static Brush Gradient(params Color[] colors)
    {
        var brush = new LinearGradientBrush { StartPoint = new Windows.Foundation.Point(0.5, 1), EndPoint = new Windows.Foundation.Point(0.5, 0) };
        for (var i = 0; i < colors.Length; i++)
        {
            brush.GradientStops.Add(new GradientStop { Color = colors[i], Offset = (double)i / (colors.Length - 1) });
        }
        return brush;
    }

    /// FeedSection.providerStyle, with SwiftUI's system colours.
    static Brush Style(string section) => section switch
    {
        "fediverse" => Gradient(Rgb(0.69, 0.32, 0.87), Rgb(0.0, 0.48, 1.0), Rgb(0.20, 0.78, 0.35), Rgb(1.0, 0.80, 0.0), Rgb(1.0, 0.23, 0.19)),
        "instagram" => Gradient(Rgb(1.0, 0.78, 0.29), Rgb(0.98, 0.49, 0.12), Rgb(0.84, 0.16, 0.46), Rgb(0.59, 0.18, 0.75)),
        _ => Tint(section) is { } tint ? new SolidColorBrush(tint) : (Brush)Application.Current.Resources["TextFillColorPrimaryBrush"],
    };

    /// FeedSection.providerTileTint: the brand colour at 20% behind Quick Access tiles.
    public static Brush? TileBackground(string section) =>
        Tint(section) is { } tint ? new SolidColorBrush(Color.FromArgb(51, tint.R, tint.G, tint.B)) : null;
}
