using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.System;

namespace Reader;

/// Links inside content open in the reader as extracted web pages, as the Mac's viewer does,
/// with back and forward through the pages visited from the open content.
public sealed partial class MainWindow
{
    readonly Stack<string?> pageBack = new();
    readonly Stack<string?> pageForward = new();
    string? openPage;

    string CurrentReaderUrl => openPage ?? openItem?.Url ?? "";

    void SetUpPageNavigation()
    {
        Label(PageBackButton, Loc.T("Browser", "AddressBar.Back"));
        Label(PageForwardButton, Loc.T("Mac", "Menu.Forward"));
        ReaderPane.PointerPressed += (_, e) =>
        {
            var properties = e.GetCurrentPoint(ReaderPane).Properties;
            if (properties.IsXButton1Pressed) e.Handled = GoBackPage();
            else if (properties.IsXButton2Pressed) e.Handled = GoForwardPage();
        };
        foreach (var (key, action) in new (VirtualKey, Func<bool>)[] { (VirtualKey.Left, GoBackPage), (VirtualKey.Right, GoForwardPage) })
        {
            var accelerator = new KeyboardAccelerator { Key = key, Modifiers = VirtualKeyModifiers.Menu };
            accelerator.Invoked += (_, e) => e.Handled = action();
            ReaderPane.KeyboardAccelerators.Add(accelerator);
        }
    }

    bool OpensInViewer(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var uri) && (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps)
        && !(settings.ValueKind == JsonValueKind.Object && settings.TryGetProperty("Reading.LinkOpenMode", out var mode)
            && mode.ValueKind == JsonValueKind.String && mode.GetString() == "browser")
        && !IsExcludedSite(url);

    void OpenContentLink(string url)
    {
        if (openItem == null || !OpensInViewer(url))
        {
            OpenLink(url);
            return;
        }
        pageBack.Push(openPage);
        pageForward.Clear();
        _ = ShowPage(url);
    }

    void ResetPageHistory()
    {
        pageBack.Clear();
        pageForward.Clear();
        openPage = null;
        UpdatePageNavigation();
    }

    bool GoBackPage()
    {
        if (pageBack.Count == 0) return false;
        pageForward.Push(openPage);
        _ = ShowPage(pageBack.Pop());
        return true;
    }

    bool GoForwardPage()
    {
        if (pageForward.Count == 0) return false;
        pageBack.Push(openPage);
        _ = ShowPage(pageForward.Pop());
        return true;
    }

    void OnPageBack(object sender, RoutedEventArgs e) => GoBackPage();

    void OnPageForward(object sender, RoutedEventArgs e) => GoForwardPage();

    void UpdatePageNavigation()
    {
        var navigating = pageBack.Count > 0 || pageForward.Count > 0;
        PageBackButton.Visibility = navigating ? Visibility.Visible : Visibility.Collapsed;
        PageForwardButton.Visibility = navigating ? Visibility.Visible : Visibility.Collapsed;
        PageBackButton.IsEnabled = pageBack.Count > 0;
        PageForwardButton.IsEnabled = pageForward.Count > 0;
        var onPage = openPage != null ? Visibility.Collapsed : Visibility.Visible;
        ReadButton.Visibility = onPage;
        BookmarkButton.Visibility = onPage;
    }

    async Task ShowPage(string? url)
    {
        openPage = url;
        UpdatePageNavigation();
        if (url == null)
        {
            if (openItem != null) await Open(openItem, returning: true);
            return;
        }
        var generation = ++readerGeneration;
        RemovePlayerView();
        var host = new Uri(url).Host;
        host = host.StartsWith("www.") ? host[4..] : host;
        ReaderContent.Children.Clear();
        ReaderContent.Children.Add(PageHeader(host, host, null, null));
        var loading = new ProgressRing { IsActive = true, Width = 24, Height = 24, Margin = new Thickness(0, 24, 0, 0) };
        ReaderContent.Children.Add(loading);
        ReaderScroll.ChangeView(null, 0, null, true);

        var result = await engine.Job("pageContent", new JsonObject { ["url"] = url });
        if (generation != readerGeneration) return;
        ReaderContent.Children.Clear();
        var browserCard = ContentRenderer.LinkCard("", Loc.T("Articles", "Article.OpenInBrowser"), url, OpenLink);
        if (!result.Ok)
        {
            ReaderContent.Children.Add(PageHeader(host, host, null, null));
            ReaderContent.Children.Add(new TextBlock { Text = result.Error, TextWrapping = TextWrapping.Wrap, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
            ReaderContent.Children.Add(browserCard);
            return;
        }
        var page = result.Result;
        var title = Json.String(page, "title") is { Length: > 0 } pageTitle ? pageTitle : host;
        DateTimeOffset? published = page.TryGetProperty("published", out var seconds) && seconds.ValueKind == JsonValueKind.Number
            ? DateTimeOffset.FromUnixTimeMilliseconds((long)(seconds.GetDouble() * 1000)) : null;
        ReaderContent.Children.Add(PageHeader(host, title, Json.String(page, "author"), published));
        var blocks = ContentRenderer.Blocks(page.GetProperty("blocks"), OpenContentLink).ToList();
        if (blocks.Count == 0) blocks.Add(browserCard);
        foreach (var element in blocks) ReaderContent.Children.Add(element);
    }

    static UIElement PageHeader(string site, string title, string? author, DateTimeOffset? published)
    {
        var header = new StackPanel { Spacing = 8, Margin = new Thickness(0, 8, 0, 8) };
        var source = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        source.Children.Add(new FontIcon { Glyph = "", FontSize = 16, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
        source.Children.Add(new TextBlock { Text = site, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"], VerticalAlignment = VerticalAlignment.Center });
        header.Children.Add(source);
        header.Children.Add(new TextBlock { Text = title, Style = (Style)Application.Current.Resources["TitleTextBlockStyle"], TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true });
        var byline = string.Join(" · ", new[] { author, published is { } date ? Dates.Long(date) : null }.Where(part => !string.IsNullOrEmpty(part)));
        if (byline.Length > 0)
        {
            header.Children.Add(new TextBlock { Text = byline, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"], Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
        }
        return header;
    }
}
