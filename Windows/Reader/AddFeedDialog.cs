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

    public bool Added { get; private set; }

    public AddFeedDialog(EngineClient engine)
    {
        this.engine = engine;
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

        var header = new Grid { ColumnSpacing = 8 };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.Children.Add(urlBox);
        Grid.SetColumn(searching, 1);
        header.Children.Add(searching);

        var stack = new StackPanel { Spacing = 12, Width = 460 };
        stack.Children.Add(header);
        stack.Children.Add(message);
        stack.Children.Add(new ScrollViewer { Content = results, MaxHeight = 360 });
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
        var feeds = result.Ok ? result.Result.EnumerateArray().ToList() : [];
        if (feeds.Count == 0)
        {
            message.Text = Loc.T("Feeds", "AddFeed.NoFeedsFound");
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

    UIElement Row(string title, string url, string siteUrl)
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
