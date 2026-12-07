using Microsoft.UI.Windowing;

namespace Reader;

/// Closing the window leaves Reader running in the notification area while periodic refresh is on,
/// as the Mac app keeps refreshing after its window closes.
public sealed partial class MainWindow
{
    TrayIcon? tray;
    bool quitting;

    void SetUpBackground()
    {
        tray = new TrayIcon(WinRT.Interop.WindowNative.GetWindowHandle(this), ShowFromTray,
            ("Reader", ShowFromTray),
            (Loc.T("Articles", "Scroll.Refresh"), () => _ = Refresh("allContent")),
            null,
            (Loc.T("Mac", "Menu.Quit", "Reader"), Quit));
        AppWindow.Closing += (_, e) =>
        {
            if (quitting || !Setting("BackgroundRefresh.Enabled", true)) return;
            e.Cancel = true;
            YouTubeSession.Shared.Stop();
            AppWindow.Hide();
            tray.Show();
        };
        Closed += (_, _) => tray.Hide();
    }

    public void ShowFromTray()
    {
        tray?.Hide();
        AppWindow.Show();
        if (AppWindow.Presenter is OverlappedPresenter { State: OverlappedPresenterState.Minimized } presenter) presenter.Restore();
        Activate();
    }

    void Quit()
    {
        quitting = true;
        Close();
    }
}
