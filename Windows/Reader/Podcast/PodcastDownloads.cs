using System.Net.Http;
using System.Text.Json.Nodes;
using Microsoft.UI.Dispatching;
using Reader.Engine;

namespace Reader;

/// Episode downloads, stored as the Apple apps store them: `<id>/<file name>` under the downloads folder.
public sealed class PodcastDownloads
{
    public static PodcastDownloads Shared { get; } = new();

    static readonly HttpClient client = CreateClient();

    readonly Dictionary<long, double> progress = [];
    readonly Dictionary<long, CancellationTokenSource> running = [];
    readonly Dictionary<long, string> completed = [];

    public event Action<long>? Changed;

    static HttpClient CreateClient()
    {
        var http = new HttpClient { Timeout = Timeout.InfiniteTimeSpan };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("Mozilla/5.0 (Windows NT 10.0; Win64; x64) Reader");
        return http;
    }

    public double? Progress(long id) => progress.TryGetValue(id, out var value) ? value : null;

    public string? CompletedPath(long id) => completed.GetValueOrDefault(id);

    public void Remember(long id, string? path)
    {
        if (path != null) completed[id] = path;
        else completed.Remove(id);
    }

    public async void Start(long id, Uri source, string folder, EngineClient engine)
    {
        if (running.ContainsKey(id)) return;
        var queue = DispatcherQueue.GetForCurrentThread();
        var cancellation = new CancellationTokenSource();
        running[id] = cancellation;
        progress[id] = 0;
        Changed?.Invoke(id);
        var name = FileName(source);
        var directory = Path.Combine(folder, id.ToString());
        var target = Path.Combine(directory, name);
        try
        {
            Directory.CreateDirectory(directory);
            using var response = await client.GetAsync(source, HttpCompletionOption.ResponseHeadersRead, cancellation.Token);
            response.EnsureSuccessStatusCode();
            var total = response.Content.Headers.ContentLength ?? 0;
            await using (var input = await response.Content.ReadAsStreamAsync(cancellation.Token))
            await using (var output = File.Create(target + ".part"))
            {
                var buffer = new byte[81920];
                long written = 0;
                var lastReport = Environment.TickCount64;
                int read;
                while ((read = await input.ReadAsync(buffer, cancellation.Token)) > 0)
                {
                    await output.WriteAsync(buffer.AsMemory(0, read), cancellation.Token);
                    written += read;
                    if (total > 0 && Environment.TickCount64 - lastReport > 200)
                    {
                        lastReport = Environment.TickCount64;
                        var fraction = (double)written / total;
                        queue.TryEnqueue(() =>
                        {
                            if (!running.ContainsKey(id)) return;
                            progress[id] = fraction;
                            Changed?.Invoke(id);
                        });
                    }
                }
            }
            File.Move(target + ".part", target, overwrite: true);
            await engine.Call("setPodcastDownload", new JsonObject { ["id"] = id, ["path"] = $"{id}/{name}" });
            completed[id] = target;
        }
        catch
        {
            try { Directory.Delete(directory, recursive: true); } catch { }
        }
        running.Remove(id);
        progress.Remove(id);
        Changed?.Invoke(id);
    }

    public void ForgetAll()
    {
        foreach (var cancellation in running.Values) cancellation.Cancel();
        var ids = completed.Keys.ToList();
        completed.Clear();
        foreach (var id in ids) Changed?.Invoke(id);
    }

    public void Cancel(long id)
    {
        if (running.TryGetValue(id, out var cancellation)) cancellation.Cancel();
    }

    public async Task Delete(long id, string folder, EngineClient engine)
    {
        try { Directory.Delete(Path.Combine(folder, id.ToString()), recursive: true); } catch { }
        completed.Remove(id);
        await engine.Call("setPodcastDownload", new JsonObject { ["id"] = id, ["path"] = null });
        Changed?.Invoke(id);
    }

    static string FileName(Uri source)
    {
        var last = Path.GetFileName(Uri.UnescapeDataString(source.AbsolutePath));
        if (string.IsNullOrEmpty(last)) return "episode.mp3";
        foreach (var invalid in Path.GetInvalidFileNameChars()) last = last.Replace(invalid, '_');
        if (last.Length > 200)
        {
            var extension = Path.GetExtension(last);
            return string.IsNullOrEmpty(extension) ? "episode.mp3" : "episode" + extension;
        }
        return last;
    }
}
