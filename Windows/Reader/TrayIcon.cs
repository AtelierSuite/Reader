using System.Runtime.InteropServices;

namespace Reader;

/// The notification area icon shown while the window is closed and Reader keeps refreshing,
/// Windows' counterpart of the Mac app staying open in the Dock.
public sealed class TrayIcon
{
    const int CallbackMessage = 0x8000 + 41;
    const int WM_LBUTTONUP = 0x0202, WM_RBUTTONUP = 0x0205, WM_CONTEXTMENU = 0x007B, NIN_SELECT = 0x0400;
    const uint NIM_ADD = 0, NIM_DELETE = 2, NIM_SETVERSION = 4;
    const uint NIF_MESSAGE = 1, NIF_ICON = 2, NIF_TIP = 4;
    const uint TPM_RETURNCMD = 0x0100, TPM_RIGHTBUTTON = 0x0002, MF_STRING = 0, MF_SEPARATOR = 0x800;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct NotifyIconData
    {
        public int cbSize;
        public IntPtr hWnd;
        public uint uID;
        public uint uFlags;
        public uint uCallbackMessage;
        public IntPtr hIcon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string szTip;
        public uint dwState, dwStateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string szInfo;
        public uint uVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string szInfoTitle;
        public uint dwInfoFlags;
        public Guid guidItem;
        public IntPtr hBalloonIcon;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct Point { public int X, Y; }

    delegate IntPtr SubclassProc(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam, UIntPtr id, UIntPtr data);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern bool Shell_NotifyIconW(uint message, ref NotifyIconData data);
    [DllImport("comctl32.dll")] static extern bool SetWindowSubclass(IntPtr hWnd, SubclassProc proc, UIntPtr id, UIntPtr data);
    [DllImport("comctl32.dll")] static extern IntPtr DefSubclassProc(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr LoadImageW(IntPtr instance, string name, uint type, int width, int height, uint flags);
    [DllImport("user32.dll")] static extern IntPtr CreatePopupMenu();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool AppendMenuW(IntPtr menu, uint flags, UIntPtr id, string? text);
    [DllImport("user32.dll")] static extern uint TrackPopupMenuEx(IntPtr menu, uint flags, int x, int y, IntPtr hWnd, IntPtr parameters);
    [DllImport("user32.dll")] static extern bool DestroyMenu(IntPtr menu);
    [DllImport("user32.dll")] static extern bool GetCursorPos(out Point point);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);

    readonly IntPtr window;
    readonly SubclassProc procedure;
    readonly IntPtr icon;
    readonly (string Label, Action Action)?[] menu;
    readonly Action open;
    bool shown;

    public TrayIcon(IntPtr window, Action open, params (string Label, Action Action)?[] menu)
    {
        this.window = window;
        this.open = open;
        this.menu = menu;
        icon = LoadImageW(IntPtr.Zero, Path.Combine(AppContext.BaseDirectory, "Assets", "Reader.ico"), 1, GetSystemMetrics(49), GetSystemMetrics(50), 0x10);
        procedure = WindowProcedure;
        SetWindowSubclass(window, procedure, 41, 0);
    }

    NotifyIconData Data() => new()
    {
        cbSize = Marshal.SizeOf<NotifyIconData>(),
        hWnd = window,
        uID = 1,
        uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP,
        uCallbackMessage = CallbackMessage,
        hIcon = icon,
        szTip = "Reader",
        szInfo = "",
        szInfoTitle = "",
        uVersion = 4,
    };

    public void Show()
    {
        if (shown) return;
        var data = Data();
        shown = Shell_NotifyIconW(NIM_ADD, ref data);
        Shell_NotifyIconW(NIM_SETVERSION, ref data);
    }

    public void Hide()
    {
        if (!shown) return;
        var data = Data();
        Shell_NotifyIconW(NIM_DELETE, ref data);
        shown = false;
    }

    IntPtr WindowProcedure(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam, UIntPtr id, UIntPtr data)
    {
        if (msg == CallbackMessage)
        {
            switch ((int)(lParam.ToInt64() & 0xFFFF))
            {
                case NIN_SELECT or WM_LBUTTONUP: open(); break;
                case WM_CONTEXTMENU or WM_RBUTTONUP: ShowMenu(); break;
            }
            return IntPtr.Zero;
        }
        return DefSubclassProc(hWnd, msg, wParam, lParam);
    }

    void ShowMenu()
    {
        var popup = CreatePopupMenu();
        for (var index = 0; index < menu.Length; index++)
        {
            if (menu[index] is { } item) AppendMenuW(popup, MF_STRING, (UIntPtr)(index + 1), item.Label);
            else AppendMenuW(popup, MF_SEPARATOR, 0, null);
        }
        GetCursorPos(out var point);
        SetForegroundWindow(window);
        var chosen = TrackPopupMenuEx(popup, TPM_RETURNCMD | TPM_RIGHTBUTTON, point.X, point.Y, window, IntPtr.Zero);
        DestroyMenu(popup);
        if (chosen > 0 && menu[chosen - 1] is { } selected) selected.Action();
    }
}
