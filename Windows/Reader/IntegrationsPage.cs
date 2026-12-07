using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Reader.Engine;

namespace Reader;

/// The Integrations tab: signing in to the services Reader fetches feeds from. Web sign-ins run in
/// a web view inside Settings and hand their cookies to Hanami, as the Mac syncs WebKit's.
public sealed class IntegrationsPage(EngineClient engine, ScrollViewer body, Func<string, bool> flag, Action<string, JsonNode?> set)
{
    sealed record Service(string Id, string Title, string SignIn, string SignOut, string Footer, string? LoginUrl, string[] CookieUrls);

    static readonly Service[] Services =
    [
        new("bluesky", "Bluesky", "Bluesky.SignIn", "Bluesky.SignOut", "Bluesky.Footer", null, []),
        new("instagram", "Instagram", "InstagramProfileFeeds.SignIn", "InstagramProfileFeeds.SignOut", "InstagramProfileFeeds.Footer",
            "https://www.instagram.com/accounts/login/", ["https://www.instagram.com", "https://instagram.com"]),
        new("pixiv", "Pixiv", "PixivFeeds.SignIn", "PixivFeeds.SignOut", "PixivFeeds.Footer",
            "https://accounts.pixiv.net/login", ["https://www.pixiv.net", "https://accounts.pixiv.net", "https://pixiv.net"]),
        new("substack", "Substack", "Substack.SignIn", "Substack.SignOut", "Substack.Footer",
            "https://substack.com/sign-in?redirect=%2F", ["https://substack.com"]),
        new("x", "X", "XProfileFeeds.SignIn", "XProfileFeeds.SignOut", "XProfileFeeds.Footer",
            "https://x.com/i/flow/login", ["https://x.com", "https://twitter.com"]),
    ];

    static string I(string key) => Loc.T("Integrations", key);

    public UIElement Page()
    {
        var page = Forms.Page();
        foreach (var service in Services)
        {
            var holder = new StackPanel();
            holder.Children.Add(Forms.Section(I(service.Title), [new ProgressRing { IsActive = true, Width = 16, Height = 16, HorizontalAlignment = HorizontalAlignment.Left }], I(service.Footer)));
            page.Children.Add(holder);
            _ = Fill(service, holder);
        }
        return page;
    }

    async Task Fill(Service service, StackPanel holder)
    {
        var result = await engine.Job("integration", new JsonObject { ["service"] = service.Id });
        var status = result.Ok ? result.Result : default;
        var signedIn = status.ValueKind == JsonValueKind.Object && status.GetProperty("signedIn").GetBoolean();
        var rows = new List<UIElement>();
        if (signedIn)
        {
            if (Json.String(status, "account") is { Length: > 0 } account)
            {
                rows.Add(Forms.Row(I("Integration.SignedInAccount"), new TextBlock { Text = account, Foreground = Forms.Secondary, IsTextSelectionEnabled = true }));
            }
            if (service.Id is "pixiv" or "bluesky")
            {
                var add = new Button { Content = I(service.Id == "pixiv" ? "Pixiv.AddFollowingFeed" : "Bluesky.AddFollowingFeed") };
                add.IsEnabled = !(status.TryGetProperty("hasFollowingFeed", out var has) && has.ValueKind == JsonValueKind.True);
                add.Click += async (_, _) =>
                {
                    add.IsEnabled = false;
                    var added = await engine.Job("addFollowingFeed", new JsonObject { ["service"] = service.Id });
                    if (!added.Ok) add.IsEnabled = true;
                };
                rows.Add(add);
            }
            var signOut = new Button { Content = I(service.SignOut) };
            signOut.Click += async (_, _) =>
            {
                signOut.IsEnabled = false;
                await engine.Job("signOutIntegration", new JsonObject { ["service"] = service.Id });
                await ClearWebCookies(service);
                await Fill(service, holder);
            };
            rows.Add(signOut);
        }
        else
        {
            var signIn = new Button { Content = I(service.SignIn), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
            signIn.Click += (_, _) => body.Content = service.Id == "bluesky" ? BlueskySignIn() : WebSignIn(service);
            rows.Add(signIn);
        }
        if (service.Id == "instagram")
        {
            rows.Add(Forms.Row(I("Instagram.HideReels"), Forms.Switch(flag("Instagram.HideReels"), on => set("Instagram.HideReels", on))));
        }
        var footer = service.Id == "instagram" ? $"{I(service.Footer)}\n{I("Instagram.HideReels.Footer")}" : I(service.Footer);
        holder.Children.Clear();
        holder.Children.Add(Forms.Section(I(service.Title), rows, footer));
    }

    StackPanel SubPage(string title, out StackPanel content)
    {
        var page = Forms.Page();
        var back = new Button { Content = new FontIcon { Glyph = "", FontSize = 14 }, Padding = new Thickness(8, 6, 8, 6) };
        back.Click += (_, _) => body.Content = Page();
        var header = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        header.Children.Add(back);
        header.Children.Add(new TextBlock { Text = title, Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"], VerticalAlignment = VerticalAlignment.Center });
        page.Children.Add(header);
        content = page;
        return page;
    }

    UIElement WebSignIn(Service service)
    {
        var page = SubPage(I(service.SignIn), out var content);
        var web = new WebView2 { Height = 380, Source = new Uri(service.LoginUrl!) };
        var done = false;
        web.NavigationCompleted += async (_, _) =>
        {
            if (done || web.CoreWebView2 == null) return;
            var cookies = new JsonArray();
            foreach (var url in service.CookieUrls)
            {
                foreach (var cookie in await web.CoreWebView2.CookieManager.GetCookiesAsync(url))
                {
                    cookies.Add(new JsonObject
                    {
                        ["name"] = cookie.Name, ["value"] = cookie.Value, ["domain"] = cookie.Domain, ["path"] = cookie.Path,
                        ["secure"] = cookie.IsSecure, ["expires"] = cookie.IsSession ? 0 : cookie.Expires,
                    });
                }
            }
            var saved = await engine.Call("saveIntegrationCookies", new JsonObject { ["service"] = service.Id, ["cookies"] = cookies });
            if (saved.Ok && saved.Result.ValueKind == JsonValueKind.True && !done && IsSignedInPage(service, web.Source))
            {
                done = true;
                body.Content = Page();
            }
        };
        content.Children.Add(web);
        return page;
    }

    static bool IsSignedInPage(Service service, Uri? location) =>
        location != null && !location.AbsoluteUri.StartsWith(service.LoginUrl!.Split('?')[0], StringComparison.OrdinalIgnoreCase)
        && !location.AbsolutePath.Contains("login", StringComparison.OrdinalIgnoreCase)
        && !location.AbsolutePath.Contains("sign-in", StringComparison.OrdinalIgnoreCase);

    static async Task ClearWebCookies(Service service)
    {
        if (service.CookieUrls.Length == 0) return;
        try
        {
            var web = new WebView2();
            await web.EnsureCoreWebView2Async();
            foreach (var url in service.CookieUrls)
            {
                foreach (var cookie in await web.CoreWebView2.CookieManager.GetCookiesAsync(url)) web.CoreWebView2.CookieManager.DeleteCookie(cookie);
            }
            web.Close();
        }
        catch (Exception)
        {
        }
    }

    UIElement BlueskySignIn()
    {
        var page = SubPage(I("Bluesky.SignIn"), out var content);
        var handle = new TextBox { Header = I("BlueskyLogin.UsernameLabel"), PlaceholderText = I("BlueskyLogin.UsernamePlaceholder") };
        var password = new PasswordBox { Header = I("BlueskyLogin.PasswordLabel"), PlaceholderText = I("BlueskyLogin.PasswordPlaceholder") };
        var error = new TextBlock { TextWrapping = TextWrapping.Wrap, Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["SystemFillColorCriticalBrush"], Visibility = Visibility.Collapsed };
        var submit = new Button { Content = I("BlueskyLogin.Submit"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        submit.Click += async (_, _) =>
        {
            if (handle.Text.Trim().Length == 0 || password.Password.Length == 0) return;
            submit.IsEnabled = false;
            error.Visibility = Visibility.Collapsed;
            var result = await engine.Job("signInBluesky", new JsonObject { ["identifier"] = handle.Text.Trim(), ["password"] = password.Password });
            submit.IsEnabled = true;
            if (result.Ok)
            {
                body.Content = Page();
                return;
            }
            error.Text = result.Error;
            error.Visibility = Visibility.Visible;
        };
        var help = new HyperlinkButton { Content = I("BlueskyLogin.CreateAppPassword"), NavigateUri = new Uri("https://bsky.app/settings/app-passwords"), Padding = new Thickness(0) };
        content.Children.Add(Forms.Section(null, [Forms.Note(I("BlueskyLogin.Prompt")), handle, password, help, error, submit]));
        return page;
    }
}
