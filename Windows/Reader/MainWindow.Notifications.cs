using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.Windows.AppLifecycle;
using Microsoft.Windows.AppNotifications;
using Microsoft.Windows.AppNotifications.Builder;

namespace Reader;

/// New content notifications, as the Mac posts them: Hanami picks the content after each refresh,
/// and feeds that notify are checked more often while Reader is in the background.
public sealed partial class MainWindow
{
    bool notificationsRegistered;
    bool windowActive = true;
    long? pendingNotificationArticle;
    bool started;
    Microsoft.UI.Dispatching.DispatcherQueueTimer? notificationTimer;

    void SetUpNotifications()
    {
        engine.Notification += OnEngineNotification;
        Activated += (_, e) => windowActive = e.WindowActivationState != WindowActivationState.Deactivated;
        try
        {
            AppNotificationManager.Default.NotificationInvoked += (_, args) =>
                DispatcherQueue.TryEnqueue(() => OpenNotification(args.Argument));
            AppNotificationManager.Default.Register();
            notificationsRegistered = true;
        }
        catch (Exception)
        {
            notificationsRegistered = false;
        }
        Closed += (_, _) =>
        {
            if (notificationsRegistered) AppNotificationManager.Default.Unregister();
        };
    }

    public void HandleActivation(AppActivationArguments arguments)
    {
        if (arguments.Kind == ExtendedActivationKind.AppNotification && arguments.Data is AppNotificationActivatedEventArgs notification)
        {
            OpenNotification(notification.Argument);
        }
        else
        {
            ShowFromTray();
        }
    }

    void OnEngineNotification(JsonElement notification)
    {
        if (!notificationsRegistered) return;
        var feedId = notification.GetProperty("feedID").GetInt64();
        if (notification.GetProperty("type").GetString() == "silence")
        {
            _ = AppNotificationManager.Default.RemoveByGroupAsync($"feed.{feedId}");
            return;
        }
        var builder = new AppNotificationBuilder()
            .AddArgument("article", notification.GetProperty("id").GetInt64().ToString())
            .AddText(Json.String(notification, "title") ?? "");
        if (Json.String(notification, "subtitle") is { Length: > 0 } subtitle) builder.SetAttributionText(subtitle);
        if (Json.String(notification, "body") is { Length: > 0 } body) builder.AddText(body);
        var toast = builder.BuildNotification();
        toast.Group = $"feed.{feedId}";
        toast.Tag = notification.GetProperty("id").GetInt64().ToString();
        AppNotificationManager.Default.Show(toast);
    }

    void OpenNotification(string argument)
    {
        ShowFromTray();
        var id = argument.Split(';').Select(part => part.Split('=')).FirstOrDefault(pair => pair.Length == 2 && pair[0] == "article")?[1];
        if (!long.TryParse(id, out var articleId)) return;
        if (!started)
        {
            pendingNotificationArticle = articleId;
            return;
        }
        _ = OpenArticle(articleId);
    }

    async Task OpenArticle(long articleId)
    {
        var result = await engine.Call("article", new JsonObject { ["id"] = articleId });
        if (!result.Ok) return;
        ShowArticleFromPlayer(ContentItem.Parse(result.Result, feeds));
    }

    async Task DidStart()
    {
        started = true;
        if (pendingNotificationArticle is { } articleId)
        {
            pendingNotificationArticle = null;
            await OpenArticle(articleId);
        }
    }

    async Task ScheduleNotificationChecks()
    {
        var result = await engine.Call("notificationCheckInterval");
        var minutes = result.Ok && result.Result.ValueKind == JsonValueKind.Number ? result.Result.GetInt32() : 0;
        notificationTimer?.Stop();
        if (minutes <= 0 || !notificationsRegistered) return;
        notificationTimer ??= DispatcherQueue.CreateTimer();
        notificationTimer.Interval = TimeSpan.FromMinutes(minutes);
        notificationTimer.IsRepeating = true;
        notificationTimer.Tick -= OnNotificationTimer;
        notificationTimer.Tick += OnNotificationTimer;
        notificationTimer.Start();
    }

    async void OnNotificationTimer(Microsoft.UI.Dispatching.DispatcherQueueTimer sender, object args)
    {
        if (windowActive && AppWindow.IsVisible) return;
        await engine.Job("refreshNotifying");
    }

    async Task SetNotifies(Feed feed, bool notifies)
    {
        feed.Notifies = notifies;
        await engine.Call("updateFeed", new JsonObject { ["id"] = feed.Id, ["notifies"] = notifies });
        await ScheduleNotificationChecks();
    }
}
