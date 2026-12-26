using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Storage.Streams;
using SystemClipboard = Windows.ApplicationModel.DataTransfer.Clipboard;

namespace Search.Windows;

internal sealed record CapturedPage(byte[] Png, int Width, int Height, bool Cropped);
internal sealed record CaptureResult(CapturedPage Page, bool Copied, string? Path);
internal sealed record CaptureElement(CaptureRect View, string Label);

internal sealed partial class TabPage
{
    internal double CaptureZoom => control.ZoomFactor;
    internal double CaptureBacking => VisualTreeHelper.GetDpi(control).DpiScaleX;
    internal Grid CaptureHost => container;

    // The WPF selection surface takes the mouse events. The page can describe
    // an element, but it never receives a command for writing files or copying.
    internal async Task<CaptureElement?> ElementAt(Point point)
    {
        if (Core == null || !visible) return null;
        var coords = JsonSerializer.Serialize(new[] { point.X / CaptureZoom, point.Y / CaptureZoom });
        var result = await Execute($$"""
            (() => {
              const [x,y] = {{coords}}, vv = window.visualViewport;
              const scale = vv?.scale || 1, left = vv?.offsetLeft || 0, top = vv?.offsetTop || 0;
              const el = document.elementFromPoint(x / scale + left, y / scale + top);
              if (!el || el === document.documentElement) return null;
              const r = el.getBoundingClientRect();
              const known = {nav:'Navigation',header:'Header',footer:'Footer',aside:'Sidebar',main:'Main',
                article:'Article',section:'Section',form:'Form',dialog:'Dialog',video:'Video',img:'Image',
                picture:'Image',svg:'Graphic',canvas:'Canvas',button:'Button',iframe:'Embed',figure:'Figure',
                table:'Table',pre:'Code'};
              const name = (el.getAttribute('aria-label') || el.getAttribute('title') || '').trim() ||
                known[el.localName] || el.localName;
              const title = (name.length > 40 ? name.slice(0,40)+'…' : name) +
                ' · ' + Math.round(r.width) + '×' + Math.round(r.height);
              return [(r.left-left)*scale, (r.top-top)*scale, r.width*scale, r.height*scale, title];
            })()
            """);
        if (result == null || result.Length > 1024 || disposed) return null;
        try
        {
            using var json = JsonDocument.Parse(result);
            var box = json.RootElement;
            if (box.ValueKind != JsonValueKind.Array || box.GetArrayLength() != 5 || box[4].ValueKind != JsonValueKind.String)
                return null;
            var numbers = new double[4];
            for (var index = 0; index < 4; index++)
            {
                if (box[index].ValueKind != JsonValueKind.Number || !box[index].TryGetDouble(out var number) ||
                    !double.IsFinite(number) || Math.Abs(number) > 100_000_000) return null;
                numbers[index] = number * CaptureZoom;
            }
            if (numbers[2] <= 0 || numbers[3] <= 0) return null;
            return new(new(numbers[0], numbers[1], numbers[2], numbers[3]), Address.Clean(box[4].GetString()!));
        }
        catch (JsonException) { return null; }
    }

    internal async Task<CapturedPage?> CapturePage(CaptureKind kind, CaptureRect view, CancellationToken token)
    {
        if (Core is not { IsSuspended: false } core || !visible) return null;
        var zoom = CaptureZoom;
        var backing = CaptureBacking;
        var revision = currentNavigationId;
        async Task<string> Request(string method, string arguments)
        {
            token.ThrowIfCancellationRequested();
            var value = await core.CallDevToolsProtocolMethodAsync(method, arguments)
                .WaitAsync(TimeSpan.FromSeconds(15), token);
            if (disposed || !visible || currentNavigationId != revision || CaptureZoom != zoom)
                throw new OperationCanceledException();
            return value;
        }

        using var layout = JsonDocument.Parse(await Request("Page.getLayoutMetrics", "{}"));
        var content = layout.RootElement.GetProperty("cssContentSize");
        var viewport = layout.RootElement.GetProperty("cssVisualViewport");
        var offsetX = viewport.GetProperty("offsetX").GetDouble();
        var offsetY = viewport.GetProperty("offsetY").GetDouble();
        var metrics = new CaptureMetrics(content.GetProperty("width").GetDouble(), content.GetProperty("height").GetDouble(),
            viewport.GetProperty("pageX").GetDouble() - offsetX, viewport.GetProperty("pageY").GetDouble() - offsetY,
            offsetX, offsetY, viewport.GetProperty("scale").GetDouble());
        var area = kind == CaptureKind.Visible
            ? new CaptureRect(offsetX, offsetY, viewport.GetProperty("clientWidth").GetDouble(), viewport.GetProperty("clientHeight").GetDouble())
            : metrics.FromView(view, zoom);
        if (CaptureGeometry.Plan(kind, area, metrics, zoom, backing) is not { } plan) return null;

        var clip = plan.Document;
        var scale = plan.ClipScale;
        // Layout metrics use CSS pixels, but WebView2's screenshot clip is in
        // device-independent pixels, including the browser's page zoom.
        var pixelsPerDip = backing * scale;
        var pixelsPerCss = zoom * pixelsPerDip;
        var pixelWidth = (int)Math.Round(clip.Width * pixelsPerCss);
        var pixelHeight = (int)Math.Round(clip.Height * pixelsPerCss);
        if (pixelWidth <= 0 || pixelHeight <= 0) return null;
        // Limit each compositor surface as well as the assembled image. A very
        // tall document can exceed a single GPU texture even under the pixel cap.
        var canvas = new WriteableBitmap(pixelWidth, pixelHeight, 96 * backing, 96 * backing, PixelFormats.Pbgra32, null);
        const int edge = 4096;
        for (var row = 0; row < pixelHeight; row += edge)
        for (var column = 0; column < pixelWidth; column += edge)
        {
            var width = Math.Min(edge, pixelWidth - column);
            var height = Math.Min(edge, pixelHeight - row);
            var args = JsonSerializer.Serialize(new
            {
                format = "png", fromSurface = true, captureBeyondViewport = true,
                clip = new
                {
                    x = clip.X * zoom + column / pixelsPerDip, y = clip.Y * zoom + row / pixelsPerDip,
                    width = width / pixelsPerDip, height = height / pixelsPerDip, scale
                }
            });
            using var json = JsonDocument.Parse(await Request("Page.captureScreenshot", args));
            var png = json.RootElement.GetProperty("data").GetBytesFromBase64();
            using var stream = new MemoryStream(png, false);
            var source = BitmapFrame.Create(stream, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
            var chunk = new FormatConvertedBitmap(source, PixelFormats.Pbgra32, null, 0);
            if (Math.Abs(chunk.PixelWidth - width) > 1 || Math.Abs(chunk.PixelHeight - height) > 1)
                throw new InvalidOperationException($"Unexpected capture dimensions {chunk.PixelWidth}×{chunk.PixelHeight}, expected {width}×{height}.");
            var pixels = new byte[chunk.PixelWidth * chunk.PixelHeight * 4];
            chunk.CopyPixels(pixels, chunk.PixelWidth * 4, 0);
            canvas.WritePixels(new Int32Rect(column, row, Math.Min(width, chunk.PixelWidth), Math.Min(height, chunk.PixelHeight)),
                pixels, chunk.PixelWidth * 4, 0);
        }
        canvas.Freeze();
        return await Task.Run(() =>
        {
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(canvas));
            using var output = new MemoryStream();
            encoder.Save(output);
            return new CapturedPage(output.ToArray(), pixelWidth, pixelHeight, plan.Cropped);
        }, token);
    }
}

internal sealed partial class BrowserWindow
{
    internal CaptureSelection? PageSelection { get; private set; }

    private void CaptureScreenshot()
    {
        if (CancelPageCapture() || !Prefs.CapturesPages ||
            (peek ?? ActivePage) is not { Core: not null, IsDisposed: false } page || !page.View.IsVisible) return;
        DismissOverlay();
        page.CancelPicker();
        PageSelection = new CaptureSelection(this, page);
        PageSelection.Show();
    }

    private bool CancelPageCapture()
    {
        if (PageSelection == null) return false;
        PageSelection.Cancel();
        return true;
    }

    internal void EndCapture(CaptureSelection selection)
    {
        if (PageSelection == selection) PageSelection = null;
    }

    internal bool IsCaptureTarget(TabPage page) => !closed && Prefs.CapturesPages &&
        (peek ?? ActivePage) == page && page.View.IsVisible && !page.IsDisposed;

    internal static ClipboardContentOptions CaptureOptions(bool isPrivate) =>
        new() { IsAllowedInHistory = !isPrivate, IsRoamable = false };

    internal async Task<CaptureResult> PublishCapture(CapturedPage page, bool isPrivate)
    {
        // Tests keep their copy in memory and write only inside --data-dir.
        var copied = false;
        try
        {
            // RandomAccessStreamReference clones its input. The managed stream
            // adapter cannot clone, so keep the PNG in a native random-access stream.
            using var input = new InMemoryRandomAccessStream();
            using (var writer = new DataWriter(input))
            {
                writer.WriteBytes(page.Png);
                await writer.StoreAsync();
                writer.DetachStream();
            }
            input.Seek(0);
            var package = new DataPackage();
            package.SetBitmap(RandomAccessStreamReference.CreateFromStream(input));
            if (app.IsTest)
            {
                var bitmap = await package.GetView().GetBitmapAsync();
                using var stream = await bitmap.OpenReadAsync();
                using var result = new MemoryStream();
                await stream.AsStreamForRead().CopyToAsync(result);
                copied = result.ToArray().SequenceEqual(page.Png);
            }
            else
            {
                copied = SystemClipboard.SetContentWithOptions(package, CaptureOptions(isPrivate));
                if (copied) SystemClipboard.Flush();
            }
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or UnauthorizedAccessException
            or NotSupportedException or IOException or ArgumentException) { copied = false; }
        var copyOnly = Prefs.CopiesCapturesOnly;
        string? path = null;
        try
        {
            if (!copyOnly)
            {
                var folder = app.IsTest ? Path.Combine(app.DataPath, "captures") : app.Fetches.FolderFor(this);
                path = await CaptureGeometry.Save(page.Png, folder, DateTimeOffset.Now, copyOnly);
            }
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException) { }
        var text = page.Cropped ? "The top of the page copied" : "Copied";
        if (!closed) Status(copied ? copyOnly ? text : path != null ? text + " and saved to " + Path.GetDirectoryName(path)
            : text + ", but couldn’t save it." : path != null ? "Saved to " + path + ", but couldn’t copy it." : "Couldn’t copy this capture.");
        return new CaptureResult(page, copied, path);
    }
}
