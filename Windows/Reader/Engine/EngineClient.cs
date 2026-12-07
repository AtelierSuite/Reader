using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Dispatching;

namespace Reader.Engine;

public sealed class EngineResult
{
    public bool Ok;
    public string? Error;
    public JsonElement Result;
    public byte[]? Payload;
}

/// Hanami (ReaderCore.dll, built from Windows/ReaderBridge), driven with JSON requests on one thread.
/// Swift treats the thread that loads the library as its main thread, so every call, and the pump
/// that runs Hanami's main-actor work between requests, happens on it.
public sealed unsafe class EngineClient
{
    const string Library = "ReaderCore";

    [DllImport(Library)] static extern int reader_call(byte* request, int requestLength, byte* input, int inputLength);
    [DllImport(Library)] static extern int reader_pump(int milliseconds);
    [DllImport(Library)] static extern IntPtr reader_response_pointer();
    [DllImport(Library)] static extern int reader_response_length();
    [DllImport(Library)] static extern IntPtr reader_payload_pointer();
    [DllImport(Library)] static extern int reader_payload_length();

    readonly BlockingCollection<Action> queue = new();
    readonly DispatcherQueue ui;
    readonly Dictionary<int, TaskCompletionSource<EngineResult>> jobs = new();

    /// Hanami's data changed: feeds, unread counts or content.
    public event Action? Changed;
    /// Refresh progress: completed, total, still loading.
    public event Action<int, int, bool>? RefreshProgress;
    /// New content in a feed with notifications on, or a feed whose notifications were turned off.
    public event Action<JsonElement>? Notification;

    public EngineClient(DispatcherQueue ui)
    {
        this.ui = ui;
        var thread = new Thread(Run, 256 * 1024 * 1024) { IsBackground = true, Name = "Reader engine" };
        thread.Start();
    }

    void Run()
    {
        while (true)
        {
            if (queue.TryTake(out var work, 15)) work();
            Pump();
        }
    }

    void Pump()
    {
        try
        {
            reader_pump(1);
        }
        catch (DllNotFoundException)
        {
            return;
        }
        var response = ReadResponse();
        using var document = JsonDocument.Parse(response);
        foreach (var e in document.RootElement.EnumerateArray())
        {
            var type = e.GetProperty("type").GetString();
            if (type == "job")
            {
                var id = e.GetProperty("id").GetInt32();
                var result = new EngineResult { Ok = e.GetProperty("ok").GetBoolean() };
                if (e.TryGetProperty("error", out var error)) result.Error = error.GetString();
                if (e.TryGetProperty("result", out var value)) result.Result = value.Clone();
                ui.TryEnqueue(() =>
                {
                    if (jobs.Remove(id, out var completion)) completion.SetResult(result);
                });
            }
            else if (type == "changed")
            {
                ui.TryEnqueue(() => Changed?.Invoke());
            }
            else if (type is "notify" or "silence")
            {
                var notification = e.Clone();
                ui.TryEnqueue(() => Notification?.Invoke(notification));
            }
            else if (type == "refresh")
            {
                var completed = e.GetProperty("completed").GetInt32();
                var total = e.GetProperty("total").GetInt32();
                var loading = e.GetProperty("loading").GetBoolean();
                ui.TryEnqueue(() => RefreshProgress?.Invoke(completed, total, loading));
            }
        }
    }

    /// Sends a request. Requests that start a job resolve when the job finishes.
    public Task<EngineResult> Call(string command, JsonObject? arguments = null, byte[]? payload = null, bool isJob = false)
    {
        var request = arguments ?? new JsonObject();
        request["cmd"] = command;
        var json = Encoding.UTF8.GetBytes(request.ToJsonString());
        var completion = new TaskCompletionSource<EngineResult>();
        queue.Add(() =>
        {
            EngineResult result;
            try
            {
                result = Invoke(json, payload);
            }
            catch (Exception error)
            {
                result = new EngineResult { Ok = false, Error = error.Message };
            }
            ui.TryEnqueue(() =>
            {
                if (isJob && result.Ok && result.Result.ValueKind == JsonValueKind.Number)
                {
                    jobs[result.Result.GetInt32()] = completion;
                }
                else
                {
                    completion.SetResult(result);
                }
            });
        });
        return completion.Task;
    }

    public Task<EngineResult> Job(string command, JsonObject? arguments = null) => Call(command, arguments, null, true);

    static byte[] ReadResponse()
    {
        var response = new byte[reader_response_length()];
        Marshal.Copy(reader_response_pointer(), response, 0, response.Length);
        return response;
    }

    static EngineResult Invoke(byte[] request, byte[]? payload)
    {
        fixed (byte* requestPointer = request)
        fixed (byte* payloadPointer = payload)
        {
            reader_call(requestPointer, request.Length, payloadPointer, payload?.Length ?? 0);
        }
        using var document = JsonDocument.Parse(ReadResponse());
        var root = document.RootElement;
        var result = new EngineResult { Ok = root.GetProperty("ok").GetBoolean() };
        if (root.TryGetProperty("error", out var error)) result.Error = error.GetString();
        if (root.TryGetProperty("result", out var value)) result.Result = value.Clone();
        var payloadLength = reader_payload_length();
        if (payloadLength > 0)
        {
            result.Payload = new byte[payloadLength];
            Marshal.Copy(reader_payload_pointer(), result.Payload, 0, payloadLength);
        }
        return result;
    }
}
