using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;

namespace Reader;

/// The unread count as an overlay on the taskbar button, Windows' counterpart of the Dock badge.
public static class TaskbarBadge
{
    [ComImport, Guid("ea1afb91-9e28-4b86-90e9-9e9f8a5eefaf"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ITaskbarList3
    {
        void HrInit();
        void AddTab(IntPtr hwnd);
        void DeleteTab(IntPtr hwnd);
        void ActivateTab(IntPtr hwnd);
        void SetActiveAlt(IntPtr hwnd);
        void MarkFullscreenWindow(IntPtr hwnd, [MarshalAs(UnmanagedType.Bool)] bool fullscreen);
        void SetProgressValue(IntPtr hwnd, ulong completed, ulong total);
        void SetProgressState(IntPtr hwnd, int flags);
        void RegisterTab(IntPtr tab, IntPtr mdi);
        void UnregisterTab(IntPtr tab);
        void SetTabOrder(IntPtr tab, IntPtr insertBefore);
        void SetTabActive(IntPtr tab, IntPtr mdi, uint reserved);
        void ThumbBarAddButtons(IntPtr hwnd, uint count, IntPtr buttons);
        void ThumbBarUpdateButtons(IntPtr hwnd, uint count, IntPtr buttons);
        void ThumbBarSetImageList(IntPtr hwnd, IntPtr imageList);
        void SetOverlayIcon(IntPtr hwnd, IntPtr icon, [MarshalAs(UnmanagedType.LPWStr)] string? description);
    }

    [ComImport, Guid("56FDF344-FD6D-11d0-958A-006097C9A090"), ClassInterface(ClassInterfaceType.None)]
    class TaskbarList { }

    [DllImport("user32.dll")]
    static extern bool DestroyIcon(IntPtr icon);

    static ITaskbarList3? taskbar;
    static string? shown;

    public static void Show(IntPtr window, int count)
    {
        var text = count <= 0 ? null : count > 99 ? "99+" : count.ToString();
        if (text == shown) return;
        try
        {
            if (taskbar == null)
            {
                taskbar = (ITaskbarList3)new TaskbarList();
                taskbar.HrInit();
            }
            if (text == null)
            {
                taskbar.SetOverlayIcon(window, IntPtr.Zero, null);
            }
            else
            {
                var icon = Render(text);
                taskbar.SetOverlayIcon(window, icon, text);
                DestroyIcon(icon);
            }
            shown = text;
        }
        catch (COMException)
        {
            // Explorer restarted or the taskbar button isn't ready yet; the next count tries again.
            taskbar = null;
        }
    }

    static IntPtr Render(string text)
    {
        using var bitmap = new Bitmap(32, 32);
        using (var graphics = Graphics.FromImage(bitmap))
        {
            graphics.SmoothingMode = SmoothingMode.AntiAlias;
            graphics.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            graphics.Clear(Color.Transparent);
            using var fill = new SolidBrush(Color.FromArgb(255, 232, 17, 35));
            graphics.FillEllipse(fill, 0, 0, 31, 31);
            using var font = new Font("Segoe UI", text.Length > 2 ? 10 : text.Length > 1 ? 13 : 16, System.Drawing.FontStyle.Bold, GraphicsUnit.Pixel);
            using var format = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
            graphics.DrawString(text, font, Brushes.White, new RectangleF(0, 1, 32, 32), format);
        }
        return bitmap.GetHicon();
    }
}
