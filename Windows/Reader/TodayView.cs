using System.Text.Json;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.Foundation;

namespace Reader;

/// Today, as the Mac lays it out: greeting, Quick Access and recent content beside rows of cards.
public sealed class TodayView : Grid
{
    public sealed record QuickAccess(string Location, string Title, string Glyph, ImageSource? Icon, string? Section = null);

    public event Action<ContentItem>? OpenArticle;
    public event Action<string>? OpenLocation;
    public event TypedEventHandler<UIElement, ContextRequestedEventArgs>? ArticleContextRequested;

    readonly StackPanel leading = new() { Spacing = 24, Padding = new Thickness(28, 24, 28, 24) };
    readonly StackPanel cards = new() { Spacing = 28, Padding = new Thickness(28, 24, 0, 24) };

    public TodayView()
    {
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(400) });
        ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var leadingScroll = new ScrollViewer { Content = leading, Background = (Brush)Application.Current.Resources["LayerOnMicaBaseAltFillColorSecondaryBrush"] };
        Children.Add(leadingScroll);
        var divider = new Border { Width = 1, Background = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"] };
        SetColumn(divider, 1);
        Children.Add(divider);
        var cardsScroll = new ScrollViewer { Content = cards };
        SetColumn(cardsScroll, 2);
        Children.Add(cardsScroll);
    }

    static Brush Resource(string key) => (Brush)Application.Current.Resources[key];

    public void Show(JsonElement today, IReadOnlyDictionary<long, Feed> feeds, IEnumerable<QuickAccess> quickAccess)
    {
        List<ContentItem> Articles(string key) => today.GetProperty(key).EnumerateArray().Select(e => ContentItem.Parse(e, feeds)).ToList();

        leading.Children.Clear();
        leading.Children.Add(Header());
        leading.Children.Add(QuickAccessGrid(quickAccess));
        var recent = Articles("recent");
        if (recent.Count > 0) leading.Children.Add(RecentContent(recent));

        cards.Children.Clear();
        var rows = new[]
        {
            (Loc.T("Home", "Today.ListenNow"), Articles("podcasts"), true),
            (Loc.T("Home", "Today.WatchNow"), Articles("videos"), false),
            (Loc.T("Home", "Today.Bookmarks"), Articles("bookmarks"), false),
            (Loc.T("Feeds", "Discover.RecentlyAccessed"), Articles("recents"), false),
        };
        foreach (var (title, articles, square) in rows)
        {
            if (articles.Count > 0) cards.Children.Add(CardRow(title, articles, square));
        }
        if (cards.Children.Count == 0)
        {
            var empty = new StackPanel { Spacing = 8, Margin = new Thickness(0, 80, 28, 0), HorizontalAlignment = HorizontalAlignment.Center };
            empty.Children.Add(new FontIcon { Glyph = "", FontSize = 36, Foreground = Resource("TextFillColorTertiaryBrush") });
            empty.Children.Add(new TextBlock { Text = Loc.T("Home", "Today.Empty.Title"), Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"], HorizontalAlignment = HorizontalAlignment.Center });
            empty.Children.Add(new TextBlock { Text = Loc.T("Home", "Today.Empty.Description"), Foreground = Resource("TextFillColorSecondaryBrush"), TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center, MaxWidth = 360 });
            cards.Children.Add(empty);
        }
    }

    static UIElement Header()
    {
        var now = DateTime.Now;
        var stack = new StackPanel { Spacing = 2 };
        stack.Children.Add(new TextBlock
        {
            Text = now.ToString("D"),
            FontWeight = FontWeights.SemiBold,
            Foreground = Resource("TextFillColorSecondaryBrush"),
        });
        var key = now.Hour switch
        {
            >= 5 and < 12 => "TodayGreeting.Morning",
            >= 12 and < 18 => "TodayGreeting.Afternoon",
            >= 18 and < 21 => "TodayGreeting.EarlyEvening",
            >= 21 => "TodayGreeting.Evening",
            _ => "TodayGreeting.LateNight",
        };
        var greeting = new TextBlock { Style = (Style)Application.Current.Resources["TitleTextBlockStyle"], TextWrapping = TextWrapping.Wrap };
        greeting.Inlines.Add(new Run { Text = Loc.T("Home", key) });
        greeting.Inlines.Add(new Run { Text = Loc.T("Home", "TodayGreeting.Period"), Foreground = Resource("AccentTextFillColorPrimaryBrush") });
        stack.Children.Add(greeting);
        return stack;
    }

    UIElement QuickAccessGrid(IEnumerable<QuickAccess> items)
    {
        var grid = new VariableSizedWrapGrid { Orientation = Orientation.Horizontal, ItemWidth = 86, ItemHeight = 96 };
        foreach (var item in items)
        {
            var tile = new StackPanel { Spacing = 6, HorizontalAlignment = HorizontalAlignment.Center };
            var square = new Border
            {
                Width = 56,
                Height = 56,
                CornerRadius = new CornerRadius(14),
                Background = (item.Section != null ? ProviderSymbols.TileBackground(item.Section) : null) ?? Resource("CardBackgroundFillColorDefaultBrush"),
                BorderBrush = Resource("CardStrokeColorDefaultBrush"),
                BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Center,
                Child = item.Icon != null
                    ? new Border { Width = 28, Height = 28, CornerRadius = new CornerRadius(6), Child = new Image { Source = item.Icon, Stretch = Stretch.UniformToFill } }
                    : (item.Section != null ? ProviderSymbols.Icon(item.Section, 28) : null)
                        ?? new FontIcon { Glyph = item.Glyph, FontSize = 22, Foreground = Resource("AccentTextFillColorPrimaryBrush") },
            };
            tile.Children.Add(square);
            tile.Children.Add(new TextBlock
            {
                Text = item.Title,
                Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
                TextAlignment = TextAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis,
                TextWrapping = TextWrapping.NoWrap,
                MaxWidth = 80,
            });
            var button = new Button
            {
                Content = tile,
                Padding = new Thickness(2, 4, 2, 4),
                Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
                BorderThickness = new Thickness(0),
                HorizontalAlignment = HorizontalAlignment.Stretch,
            };
            var location = item.Location;
            button.Click += (_, _) => OpenLocation?.Invoke(location);
            grid.Children.Add(button);
        }
        return grid;
    }

    UIElement RecentContent(List<ContentItem> articles)
    {
        var section = new StackPanel { Spacing = 10 };
        section.Children.Add(new TextBlock { Text = Loc.T("Browser", "StartPage.RecentContent"), Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"] });
        var list = new StackPanel
        {
            CornerRadius = new CornerRadius(12),
            Background = Resource("CardBackgroundFillColorDefaultBrush"),
            BorderBrush = Resource("CardStrokeColorDefaultBrush"),
            BorderThickness = new Thickness(1),
            Padding = new Thickness(0, 4, 0, 4),
        };
        foreach (var article in articles)
        {
            var row = new Grid { ColumnSpacing = 12, Padding = new Thickness(12, 8, 12, 8) };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.Children.Add(Thumbnail(article, 44, 44, article.Thumbnail));
            var labels = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            labels.Children.Add(new TextBlock { Text = article.Title, TextWrapping = TextWrapping.Wrap, MaxLines = 2, TextTrimming = TextTrimming.CharacterEllipsis });
            labels.Children.Add(Caption(article.FeedTitle));
            SetColumn(labels, 1);
            row.Children.Add(labels);
            list.Children.Add(Pressable(row, article));
        }
        section.Children.Add(list);
        return section;
    }

    UIElement CardRow(string title, List<ContentItem> articles, bool square)
    {
        var section = new StackPanel { Spacing = 10 };
        section.Children.Add(new TextBlock { Text = title, Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"] });
        var strip = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 14, Padding = new Thickness(0, 0, 28, 12) };
        var width = square ? 160.0 : 240.0;
        foreach (var article in articles)
        {
            var card = new StackPanel { Width = width, Spacing = 6 };
            card.Children.Add(Thumbnail(article, width, square ? width : width * 9 / 16, article.LargeImage));
            card.Children.Add(new TextBlock { Text = article.Title, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap, MaxLines = 2, TextTrimming = TextTrimming.CharacterEllipsis });
            card.Children.Add(Caption(article.FeedTitle));
            strip.Children.Add(Pressable(card, article));
        }
        section.Children.Add(new ScrollViewer
        {
            Content = strip,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollMode = ScrollMode.Enabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollMode = ScrollMode.Disabled,
        });
        return section;
    }

    static UIElement Thumbnail(ContentItem article, double width, double height, ImageSource? source)
    {
        var placeholder = new Border
        {
            Width = width,
            Height = height,
            CornerRadius = new CornerRadius(width < 60 ? 8 : 10),
            Background = Resource("ControlAltFillColorTertiaryBrush"),
        };
        var image = source ?? article.FeedIcon;
        placeholder.Child = image == null
            ? new FontIcon { Glyph = "", FontSize = width < 60 ? 16 : 28, Foreground = Resource("TextFillColorTertiaryBrush") }
            : source != null
                ? new Image { Source = image, Stretch = Stretch.UniformToFill }
                : new Image { Source = image, Width = Math.Min(48, width / 2), Height = Math.Min(48, width / 2), Stretch = Stretch.Uniform };
        return placeholder;
    }

    static TextBlock Caption(string text) => new()
    {
        Text = text,
        Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
        Foreground = Resource("TextFillColorSecondaryBrush"),
        TextTrimming = TextTrimming.CharacterEllipsis,
        TextWrapping = TextWrapping.NoWrap,
    };

    UIElement Pressable(UIElement content, ContentItem article)
    {
        var button = new Button
        {
            Content = content,
            DataContext = article,
            Padding = new Thickness(0),
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderThickness = new Thickness(0),
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
        };
        button.Click += (_, _) => OpenArticle?.Invoke(article);
        button.ContextRequested += (sender, e) => ArticleContextRequested?.Invoke(sender, e);
        return button;
    }
}
