using Microsoft.UI.Xaml;

namespace Reader;

public partial class App : Application
{
    Window? window;

    public App()
    {
#if DEBUG
        File.Delete(CrashLog);
        UnhandledException += (_, e) => Log($"Unhandled: {e.Message}\n{e.Exception}\n\n");
#endif
        InitializeComponent();
    }

#if DEBUG
    static readonly string CrashLog = Path.Combine(Path.GetTempPath(), "Reader-crash.txt");

    // No FirstChanceException hook: on win-arm64, work done in one crashed the runtime (0x80131506) mid-dispatch.
    static void Log(string text)
    {
        try { File.AppendAllText(CrashLog, text); }
        catch { }
    }
#endif

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        Loc.Load();
        var arguments = Environment.GetCommandLineArgs();
        window = new MainWindow(arguments.Skip(1).FirstOrDefault(argument => !argument.StartsWith("--")));
        window.Activate();
    }
}
