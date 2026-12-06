using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace Reader;

public sealed class PictureInPicture
{
    public static PictureInPicture Shared { get; } = new();

    public bool IsActive { get; private set; }
    public event Action? Changed;

    PictureInPictureWindow? window;
    Panel? inlineContainer;

    public void Toggle(YouTubeSession session)
    {
        if (IsActive) Exit(session, returningToContent: true);
        else Enter(session);
    }

    public void Enter(YouTubeSession session)
    {
        if (IsActive || session.WebView is not { } webView) return;
        window ??= new PictureInPictureWindow(session, this);
        session.SetVideoOnlyLayout(true);
        inlineContainer = webView.Parent as Panel;
        inlineContainer?.Children.Remove(webView);
        window.Hold(webView);
        window.Present(session.AspectRatio);
        IsActive = true;
        Changed?.Invoke();
    }

    public void Exit(YouTubeSession session, bool returningToContent)
    {
        if (!IsActive) return;
        IsActive = false;
        var webView = window?.Release();
        if (webView != null)
        {
            if (inlineContainer is FrameworkElement { IsLoaded: true })
            {
                YouTubeSession.PrepareToMove(webView);
                inlineContainer.Children.Insert(0, webView);
            }
            else if (returningToContent)
            {
                // The reader moved on; reopening the video adopts this web view.
                session.RequestShowArticle();
            }
            session.SetVideoOnlyLayout(false);
        }
        window?.Dismiss();
        inlineContainer = null;
        Changed?.Invoke();
    }

    public void Shutdown() => window?.Shutdown();

    public WebView2? Reclaim(YouTubeSession session)
    {
        if (!IsActive) return null;
        inlineContainer = null;
        IsActive = false;
        var webView = window?.Release();
        window?.Dismiss();
        session.SetVideoOnlyLayout(false);
        Changed?.Invoke();
        return webView;
    }
}
