using System.Runtime.InteropServices;
using System.Windows.Threading;
using Windows.Devices.Enumeration;
using Windows.Devices.Midi;
using Windows.Storage.Streams;

namespace Search.Windows;

internal sealed record WebMIDIDevice(string Id, string Name, string Manufacturer = "", string Version = "");
internal sealed record WebMIDIMessage(string Id, int[] Data);

internal interface IWebMIDIInput : IDisposable
{
    Task StartAsync();
    IReadOnlyList<WebMIDIDevice> Inputs { get; }
    event Action<IReadOnlyList<WebMIDIDevice>?, IReadOnlyList<WebMIDIMessage>?>? Changed;
}

internal sealed class WindowsMIDIInput(Dispatcher dispatcher) : IWebMIDIInput
{
    private const int BatchLimit = 1024;
    private const string ManufacturerProperty = "System.Devices.Manufacturer";
    private sealed class Device(string id, DeviceInformation information)
    {
        internal string Id { get; } = id;
        internal MidiInPort? Port { get; set; }
        internal DeviceInformation Information { get; } = information;
        internal WebMIDIDevice Exposed => new(Id, Information.Name.Length == 0 ? "MIDI Input" : Information.Name,
            Information.Properties.TryGetValue(ManufacturerProperty, out var value) && value is string name ? name : "");
    }

    private readonly Dictionary<string, string> ids = [];
    private readonly Dictionary<string, Device> devices = [];
    private readonly HashSet<Device> connected = [];
    private readonly List<WebMIDIMessage> batch = [];
    private readonly TaskCompletionSource ready = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private readonly CancellationTokenSource lifetime = new();
    private DeviceWatcher? watcher;
    private DispatcherTimer? delivery;
    private bool enumerated;
    private bool disposed;
    private int opening;
    private bool changed;

    public event Action<IReadOnlyList<WebMIDIDevice>?, IReadOnlyList<WebMIDIMessage>?>? Changed;

    public IReadOnlyList<WebMIDIDevice> Inputs => devices.Values.Where(device => device.Port is not null)
        .Select(device => device.Exposed).OrderBy(device => device.Id, StringComparer.Ordinal).ToArray();

    public async Task StartAsync()
    {
        watcher = DeviceInformation.CreateWatcher(MidiInPort.GetDeviceSelector(), [ManufacturerProperty]);
        watcher.Added += Added;
        watcher.Removed += Removed;
        watcher.Updated += Updated;
        watcher.EnumerationCompleted += Enumerated;
        watcher.Stopped += WatcherStopped;
        watcher.Start();
        await ready.Task.WaitAsync(TimeSpan.FromSeconds(10), lifetime.Token);
        if (disposed) return;
        delivery = new DispatcherTimer(DispatcherPriority.Background, dispatcher) { Interval = TimeSpan.FromMilliseconds(16) };
        delivery.Tick += Deliver;
        delivery.Start();
    }

    private void Added(DeviceWatcher sender, DeviceInformation information) =>
        dispatcher.BeginInvoke(() => _ = Open(information));

    private async Task Open(DeviceInformation information)
    {
        if (disposed || devices.ContainsKey(information.Id)) return;
        if (!ids.TryGetValue(information.Id, out var id))
            ids[information.Id] = id = Guid.NewGuid().ToString("N");
        var device = new Device(id, information);
        devices.Add(information.Id, device);
        opening++;
        MidiInPort? port = null;
        try
        {
            port = await MidiInPort.FromIdAsync(information.Id).AsTask(lifetime.Token);
            if (port is null || disposed || !devices.TryGetValue(information.Id, out var current) || current != device)
                return;
            port.MessageReceived += (_, args) => Read(device, args);
            device.Port = port;
            lock (batch) connected.Add(device);
            port = null;
            changed = true;
        }
        catch (Exception error) when (DeviceError(error)) { }
        finally
        {
            ClosePort(port);
            opening--;
            MarkReady();
        }
    }

    private void Removed(DeviceWatcher sender, DeviceInformationUpdate update) =>
        dispatcher.BeginInvoke(() =>
        {
            if (disposed || !devices.Remove(update.Id, out var device)) return;
            lock (batch)
            {
                connected.Remove(device);
                batch.RemoveAll(message => message.Id == device.Id);
            }
            ClosePort(device.Port);
            changed = true;
        });

    private void Updated(DeviceWatcher sender, DeviceInformationUpdate update) =>
        dispatcher.BeginInvoke(() =>
        {
            if (disposed || !devices.TryGetValue(update.Id, out var device)) return;
            device.Information.Update(update);
            if (device.Port is not null) changed = true;
        });

    private void Enumerated(DeviceWatcher sender, object args) =>
        dispatcher.BeginInvoke(() =>
        {
            enumerated = true;
            MarkReady();
        });

    private void WatcherStopped(DeviceWatcher sender, object args) =>
        dispatcher.BeginInvoke(() =>
        {
            if (disposed) return;
            if (!ready.TrySetException(new InvalidOperationException("The MIDI input watcher stopped.")))
            {
                Dispose();
                Changed?.Invoke([], null);
            }
        });

    private void MarkReady()
    {
        if (enumerated && opening == 0) ready.TrySetResult();
    }

    private void Read(Device device, MidiMessageReceivedEventArgs args)
    {
        try
        {
            var message = args.Message;
            if (message.Type == MidiMessageType.SystemExclusive) return;
            var data = message.RawData;
            if (data.Length is < 1 or > 3) return;
            using var reader = DataReader.FromBuffer(data);
            var status = reader.ReadByte();
            if (WebMIDI.InputLength(status) != data.Length) return;
            var bytes = new int[data.Length];
            bytes[0] = status;
            for (var index = 1; index < bytes.Length; index++)
            {
                var value = reader.ReadByte();
                if (value >= 0x80) return;
                bytes[index] = value;
            }
            lock (batch)
                if (connected.Contains(device) && batch.Count < BatchLimit) batch.Add(new(device.Id, bytes));
        }
        catch (Exception error) when (DeviceError(error)) { }
    }

    private void Deliver(object? sender, EventArgs args)
    {
        if (disposed) return;
        WebMIDIMessage[]? messages = null;
        lock (batch)
        {
            if (batch.Count > 0) messages = batch.ToArray();
            batch.Clear();
        }
        var inputs = changed ? Inputs : null;
        changed = false;
        if (inputs is not null || messages is not null) Changed?.Invoke(inputs, messages);
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        delivery?.Stop();
        lifetime.Cancel();
        lifetime.Dispose();
        if (watcher is { } handle)
        {
            handle.Added -= Added;
            handle.Removed -= Removed;
            handle.Updated -= Updated;
            handle.EnumerationCompleted -= Enumerated;
            handle.Stopped -= WatcherStopped;
            try
            {
                if (handle.Status is DeviceWatcherStatus.Started or DeviceWatcherStatus.EnumerationCompleted)
                    handle.Stop();
            }
            catch (Exception error) when (DeviceError(error)) { }
        }
        lock (batch)
        {
            connected.Clear();
            batch.Clear();
        }
        foreach (var device in devices.Values) ClosePort(device.Port);
        devices.Clear();
    }

    private static void ClosePort(MidiInPort? port)
    {
        try { port?.Dispose(); }
        catch (Exception error) when (DeviceError(error)) { }
    }

    private static bool DeviceError(Exception error) =>
        error is COMException or InvalidOperationException or ArgumentException or OperationCanceledException or UnauthorizedAccessException;
}
