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
        new("youtube", "YouTube", "YouTubePlayer.SignIn", "YouTubePlayer.SignOut", "YouTubePlayer.Footer",
            "https://accounts.google.com/ServiceLogin?service=youtube&continue=https://www.youtube.com/",
            ["https://www.youtube.com", "https://youtube.com", "https://accounts.google.com", "https://www.google.com", "https://google.com"]),
        new("x", "X", "XProfileFeeds.SignIn", "XProfileFeeds.SignOut", "XProfileFeeds.Footer",
            "https://x.com/i/flow/login", ["https://x.com", "https://twitter.com"]),
    ];

    static string I(string key) => Loc.T("Integrations", key);

    WebView2? cookieView;

    public UIElement Page()
    {
        var page = Forms.Page();
        cookieView = new WebView2 { Height = 1, Width = 1, Opacity = 0, IsHitTestVisible = false, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top };
        var root = new Grid();
        root.Children.Add(page);
        root.Children.Add(cookieView);
        foreach (var service in Services)
        {
            var holder = new StackPanel();
            holder.Children.Add(Forms.Section(I(service.Title), [new ProgressRing { IsActive = true, Width = 16, Height = 16, HorizontalAlignment = HorizontalAlignment.Left }], I(service.Footer)));
            page.Children.Add(holder);
            _ = Fill(service, holder);
        }
        return root;
    }

    async Task Fill(Service service, StackPanel holder)
    {
        JsonElement status = default;
        bool signedIn;
        if (service.Id == "youtube")
        {
            var cookies = await WebCookies(service);
            signedIn = HasYouTubeSession(cookies);
            if (signedIn)
            {
                var account = await engine.Job("youTubeAccount", new JsonObject { ["cookies"] = cookies });
                status = JsonDocument.Parse(new JsonObject { ["account"] = account.Ok && account.Result.ValueKind == JsonValueKind.String ? account.Result.GetString() : null }.ToJsonString()).RootElement;
            }
        }
        else
        {
            var result = await engine.Job("integration", new JsonObject { ["service"] = service.Id });
            status = result.Ok ? result.Result : default;
            signedIn = status.ValueKind == JsonValueKind.Object && status.GetProperty("signedIn").GetBoolean();
        }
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
            if (service.Id == "youtube")
            {
                var import = new Button { Content = I("YouTube.ImportSubscriptions") + "…" };
                import.Click += (_, _) => body.Content = Subscriptions(service);
                rows.Add(import);
            }
            var signOut = new Button { Content = I(service.SignOut) };
            signOut.Click += async (_, _) =>
            {
                signOut.IsEnabled = false;
                if (service.Id != "youtube") await engine.Job("signOutIntegration", new JsonObject { ["service"] = service.Id });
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
        var footer = service.Id switch
        {
            "instagram" => $"{I(service.Footer)}\n{I("Instagram.HideReels.Footer")}",
            "youtube" when signedIn => $"{I(service.Footer)}\n{I("YouTube.ImportSubscriptions.Footer")}",
            _ => I(service.Footer),
        };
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
            var cookies = await Collect(web.CoreWebView2, service);
            bool signedIn;
            if (service.Id == "youtube")
            {
                signedIn = HasYouTubeSession(cookies) && web.Source?.Host.EndsWith("youtube.com") == true;
            }
            else
            {
                var saved = await engine.Call("saveIntegrationCookies", new JsonObject { ["service"] = service.Id, ["cookies"] = cookies });
                signedIn = saved.Ok && saved.Result.ValueKind == JsonValueKind.True && IsSignedInPage(service, web.Source);
            }
            if (signedIn && !done)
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

    static async Task<JsonArray> Collect(Microsoft.Web.WebView2.Core.CoreWebView2 core, Service service)
    {
        var cookies = new JsonArray();
        var seen = new HashSet<string>();
        foreach (var url in service.CookieUrls)
        {
            foreach (var cookie in await core.CookieManager.GetCookiesAsync(url))
            {
                if (!seen.Add($"{cookie.Domain}|{cookie.Path}|{cookie.Name}")) continue;
                cookies.Add(new JsonObject
                {
                    ["name"] = cookie.Name, ["value"] = cookie.Value, ["domain"] = cookie.Domain, ["path"] = cookie.Path,
                    ["secure"] = cookie.IsSecure, ["expires"] = cookie.IsSession ? 0 : cookie.Expires,
                });
            }
        }
        return cookies;
    }

    static bool HasYouTubeSession(JsonArray cookies) => cookies.Any(cookie =>
        cookie!["domain"]!.GetValue<string>().EndsWith("youtube.com", StringComparison.OrdinalIgnoreCase)
        && cookie["name"]!.GetValue<string>() is "SID" or "LOGIN_INFO");

    async Task<Microsoft.Web.WebView2.Core.CoreWebView2?> CookieWebView()
    {
        if (cookieView == null) return null;
        try
        {
            await cookieView.EnsureCoreWebView2Async();
            return cookieView.CoreWebView2;
        }
        catch (Exception)
        {
            return null;
        }
    }

    async Task<JsonArray> WebCookies(Service service) =>
        await CookieWebView() is { } core ? await Collect(core, service) : [];

    async Task ClearWebCookies(Service service)
    {
        if (service.CookieUrls.Length == 0 || await CookieWebView() is not { } core) return;
        foreach (var url in service.CookieUrls)
        {
            foreach (var cookie in await core.CookieManager.GetCookiesAsync(url)) core.CookieManager.DeleteCookie(cookie);
        }
    }

    UIElement Subscriptions(Service service)
    {
        var page = SubPage(I("YouTube.ImportSubscriptions.Title"), out var content);
        var holder = new StackPanel { Spacing = 12 };
        content.Children.Add(holder);
        var view = cookieView;
        if (view != null && view.Parent is Panel old) old.Children.Remove(view);
        if (view != null) content.Children.Add(view);
        _ = LoadSubscriptions(service, holder);
        return page;
    }

    async Task LoadSubscriptions(Service service, StackPanel holder)
    {
        holder.Children.Clear();
        var loading = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        loading.Children.Add(new ProgressRing { IsActive = true, Width = 16, Height = 16 });
        loading.Children.Add(Forms.Note(I("YouTube.ImportSubscriptions.Loading")));
        holder.Children.Add(loading);
        var result = await engine.Job("youTubeSubscriptions", new JsonObject { ["cookies"] = await WebCookies(service) });
        holder.Children.Clear();
        if (!result.Ok)
        {
            var retry = new Button { Content = I("YouTube.ImportSubscriptions.Retry") };
            retry.Click += async (_, _) => await LoadSubscriptions(service, holder);
            holder.Children.Add(Forms.Section(I("YouTube.ImportSubscriptions.ErrorTitle"), [Forms.Note(I("YouTube.ImportSubscriptions.ErrorDescription")), retry]));
            return;
        }
        var subscriptions = result.Result.EnumerateArray().Select(entry => entry.Clone()).ToList();
        if (subscriptions.Count == 0)
        {
            holder.Children.Add(Forms.Section(I("YouTube.ImportSubscriptions.EmptyTitle"), [Forms.Note(I("YouTube.ImportSubscriptions.EmptyDescription"))]));
            return;
        }
        var boxes = new List<(CheckBox Box, JsonElement Subscription)>();
        var rows = new List<UIElement>();
        foreach (var subscription in subscriptions)
        {
            var added = subscription.GetProperty("added").GetBoolean();
            var title = Json.String(subscription, "title") ?? "";
            var label = new StackPanel();
            label.Children.Add(new TextBlock { Text = title, TextTrimming = TextTrimming.CharacterEllipsis });
            var detail = added ? I("YouTube.ImportSubscriptions.Added") : Json.String(subscription, "handle");
            if (!string.IsNullOrEmpty(detail)) label.Children.Add(new TextBlock { Text = detail, Foreground = Forms.Secondary, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"] });
            var box = new CheckBox { Content = label, IsChecked = true, IsEnabled = !added };
            if (!added) boxes.Add((box, subscription));
            rows.Add(box);
        }
        var import = new Button { Content = I("YouTube.ImportSubscriptions"), Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        var toggle = new Button { Content = I("YouTube.ImportSubscriptions.DeselectAll") };
        void Update()
        {
            var all = boxes.Count > 0 && boxes.All(entry => entry.Box.IsChecked == true);
            toggle.Content = I(all ? "YouTube.ImportSubscriptions.DeselectAll" : "YouTube.ImportSubscriptions.SelectAll");
            toggle.IsEnabled = boxes.Count > 0;
            import.IsEnabled = boxes.Any(entry => entry.Box.IsChecked == true);
        }
        foreach (var (box, _) in boxes)
        {
            box.Checked += (_, _) => Update();
            box.Unchecked += (_, _) => Update();
        }
        toggle.Click += (_, _) =>
        {
            var select = !boxes.All(entry => entry.Box.IsChecked == true);
            foreach (var (box, _) in boxes) box.IsChecked = select;
        };
        import.Click += async (_, _) =>
        {
            import.IsEnabled = false;
            var chosen = new JsonArray(boxes.Where(entry => entry.Box.IsChecked == true)
                .Select(entry => (JsonNode)JsonNode.Parse(entry.Subscription.GetRawText())!).ToArray());
            await engine.Call("importYouTubeSubscriptions", new JsonObject { ["subscriptions"] = chosen });
            body.Content = Page();
        };
        Update();
        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        actions.Children.Add(import);
        actions.Children.Add(toggle);
        holder.Children.Add(actions);
        holder.Children.Add(Forms.Section(null, rows, I("YouTube.ImportSubscriptions.Footer")));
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
