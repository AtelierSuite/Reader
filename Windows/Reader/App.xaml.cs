using Microsoft.UI.Xaml;

namespace Reader;

public partial class App : Application
{
    Window? window;

    public App()
    {
#if DEBUG
        var log = Path.Combine(Path.GetTempPath(), "Reader-crash.txt");
        File.Delete(log);
        AppDomain.CurrentDomain.FirstChanceException += (_, e) => File.AppendAllText(log, $"{e.Exception}\n\n");
        UnhandledException += (_, e) => File.AppendAllText(log, $"Unhandled: {e.Message}\n{e.Exception}\n\n");
#endif
        InitializeComponent();
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        Loc.Load();
        var arguments = Environment.GetCommandLineArgs();
        window = new MainWindow(arguments.Skip(1).FirstOrDefault(argument => !argument.StartsWith("--")));
        window.Activate();
    }
}
