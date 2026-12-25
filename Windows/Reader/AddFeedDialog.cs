using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Reader.Engine;

namespace Reader;

/// Follow New Feed: finds the feeds a URL or site offers and follows the ones picked, as the Mac's sheet does.
public sealed class AddFeedDialog : ContentDialog
{
    readonly EngineClient engine;
    readonly TextBox urlBox = new();
    readonly StackPanel results = new() { Spacing = 6 };
    readonly TextBlock message = new() { TextWrapping = TextWrapping.Wrap };
    readonly ProgressRing searching = new() { IsActive = false, Width = 20, Height = 20, Visibility = Visibility.Collapsed };

    readonly HashSet<string> subscribed;
    readonly HashSet<string> addingPacks = new();

    public bool Added { get; private set; }

    public AddFeedDialog(EngineClient engine, IEnumerable<string> subscribedURLs)
    {
        this.engine = engine;
        subscribed = subscribedURLs.ToHashSet();
        Title = Loc.T("Feeds", "AddFeed.Title");
        CloseButtonText = Loc.T("Shared.Cancel");
        PrimaryButtonText = Loc.T("Feeds", "AddFeed.Search");
        DefaultButton = ContentDialogButton.Primary;
        urlBox.PlaceholderText = Loc.T("Feeds", "AddFeed.URLPlaceholder");
        urlBox.KeyDown += (sender, e) =>
        {
            if (e.Key != Windows.System.VirtualKey.Enter) return;
            e.Handled = true;
            _ = Search();
        };
        message.Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"];
        message.Text = Loc.T("Feeds", "AddFeed.Section.SearchFooter.%@", "Reader");
        ShowStarterPacks();

        var header = new Grid { ColumnSpacing = 8 };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.Children.Add(urlBox);
        Grid.SetColumn(searching, 1);
        header.Children.Add(searching);

        var stack = new StackPanel { Spacing = 12, Width = 460 };
        stack.Children.Add(header);
        stack.Children.Add(message);
        stack.Children.Add(new ScrollViewer { Content = results, MaxHeight = 400, Padding = new Thickness(0, 0, 14, 0) });
        Content = stack;

        PrimaryButtonClick += (sender, e) =>
        {
            e.Cancel = true;
            _ = Search();
        };
        Opened += (_, _) => urlBox.Focus(FocusState.Programmatic);
    }

    async Task Search()
    {
        if (string.IsNullOrWhiteSpace(urlBox.Text)) return;
        results.Children.Clear();
        searching.Visibility = Visibility.Visible;
        searching.IsActive = true;
        message.Text = "";
        var result = await engine.Job("discover", new JsonObject { ["url"] = urlBox.Text });
        searching.IsActive = false;
        searching.Visibility = Visibility.Collapsed;
        var feeds = new List<System.Text.Json.JsonElement>();
        string? discoveryError = null;
        if (result.Ok)
        {
            if (result.Result.ValueKind == System.Text.Json.JsonValueKind.Object)
            {
                if (result.Result.TryGetProperty("feeds", out var feedsElement) && feedsElement.ValueKind == System.Text.Json.JsonValueKind.Array)
                    feeds = feedsElement.EnumerateArray().ToList();
                discoveryError = Json.String(result.Result, "error");
            }
            else if (result.Result.ValueKind == System.Text.Json.JsonValueKind.Array)
            {
                feeds = result.Result.EnumerateArray().ToList();
            }
        }
        if (feeds.Count == 0)
        {
            message.Text = string.IsNullOrEmpty(discoveryError) ? Loc.T("Feeds", "AddFeed.NoFeedsFound") : discoveryError;
            return;
        }
        message.Text = Loc.T("Feeds", "AddFeed.Section.Discovered");
        foreach (var feed in feeds)
        {
            var title = feed.GetProperty("title").GetString() ?? "";
            var url = feed.GetProperty("url").GetString() ?? "";
            var siteUrl = feed.GetProperty("siteURL").GetString() ?? url;
            results.Children.Add(Row(title, url, siteUrl));
        }
    }

    void ShowStarterPacks()
    {
        var topics = SuggestedFeeds.TopicsForCurrentRegion();
        if (topics.Count == 0) return;
        results.Children.Clear();
        results.Children.Add(new TextBlock { Text = Loc.T("Feeds", "SuggestedFeeds.StarterPacks.Header"), Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"] });
        foreach (var topic in topics) results.Children.Add(PackRow(topic));
        results.Children.Add(new TextBlock
        {
            Text = Loc.T("Feeds", "SuggestedFeeds.StarterPacks.Footer"),
            TextWrapping = TextWrapping.Wrap,
            Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
            Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
        });
    }

    UIElement PackRow(SuggestedTopic topic)
    {
        var sites = topic.StarterPackSites;
        var grid = Card();
        grid.ColumnDefinitions.Insert(0, new ColumnDefinition { Width = GridLength.Auto });
        var icon = new FontIcon { Glyph = topic.Glyph, FontSize = 18, Foreground = (Brush)Application.Current.Resources["AccentTextFillColorPrimaryBrush"], VerticalAlignment = VerticalAlignment.Center };
        grid.Children.Add(icon);

        var labels = new StackPanel();
        var titleLine = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        titleLine.Children.Add(new TextBlock { Text = topic.LocalizedTitle });
        titleLine.Children.Add(Secondary(Loc.T("Feeds", "SuggestedFeeds.StarterPacks.FeedCount.%lld", sites.Count), VerticalAlignment.Center));
        labels.Children.Add(titleLine);
        labels.Children.Add(Secondary(string.Join(", ", sites.Take(3).Select(site => site.Title))));
        Grid.SetColumn(labels, 1);
        grid.Children.Add(labels);

        var action = new ContentControl { VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(action, 2);
        grid.Children.Add(action);

        void Update()
        {
            if (sites.All(site => subscribed.Contains(site.FeedUrl)))
            {
                action.Content = Secondary(Loc.T("Feeds", "SuggestedFeeds.StarterPacks.Added"), VerticalAlignment.Center);
            }
            else if (addingPacks.Contains(topic.Title))
            {
                action.Content = new ProgressRing { IsActive = true, Width = 20, Height = 20 };
            }
            else
            {
                var add = new Button { Content = Loc.T("Feeds", "SuggestedFeeds.StarterPacks.AddPack") };
                add.Click += async (_, _) =>
                {
                    addingPacks.Add(topic.Title);
                    Update();
                    foreach (var site in sites.Where(site => !subscribed.Contains(site.FeedUrl)).ToList())
                    {
                        var result = await engine.Job("addFeed", new JsonObject { ["url"] = site.FeedUrl, ["title"] = site.Title });
                        if (result.Ok)
                        {
                            subscribed.Add(site.FeedUrl);
                            Added = true;
                        }
                    }
                    addingPacks.Remove(topic.Title);
                    Update();
                };
                action.Content = add;
            }
        }
        Update();
        return grid;
    }

    static TextBlock Secondary(string text, VerticalAlignment alignment = VerticalAlignment.Top) => new()
    {
        Text = text,
        TextTrimming = TextTrimming.CharacterEllipsis,
        TextWrapping = TextWrapping.NoWrap,
        VerticalAlignment = alignment,
        Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
        Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
    };

    static Grid Card()
    {
        var grid = new Grid
        {
            ColumnSpacing = 12,
            Padding = new Thickness(12, 8, 8, 8),
            CornerRadius = new CornerRadius(6),
            Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
        };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        return grid;
    }

    UIElement Row(string title, string url, string siteUrl)
    {
        var grid = Card();
        var labels = new StackPanel();
        labels.Children.Add(new TextBlock { Text = title, TextTrimming = TextTrimming.CharacterEllipsis });
        labels.Children.Add(new TextBlock
        {
            Text = url,
            TextTrimming = TextTrimming.CharacterEllipsis,
            Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
            Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
        });
        grid.Children.Add(labels);
        var follow = new Button { Content = Loc.T("Feeds", "AddFeed.Follow"), Style = (Style)Application.Current.Resources["AccentButtonStyle"], VerticalAlignment = VerticalAlignment.Center };
        follow.Click += async (_, _) =>
        {
            follow.IsEnabled = false;
            var result = await engine.Job("addFeed", new JsonObject { ["url"] = url, ["title"] = title, ["siteURL"] = siteUrl });
            if (result.Ok)
            {
                Added = true;
                follow.Content = new FontIcon { Glyph = "", FontSize = 14 };
            }
            else
            {
                follow.IsEnabled = true;
                message.Text = result.Error ?? Loc.T("Feeds", "AddFeed.FeedUnavailable");
            }
        };
        Grid.SetColumn(follow, 1);
        grid.Children.Add(follow);
        return grid;
    }
}
