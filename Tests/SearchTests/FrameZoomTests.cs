using System.Globalization;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    // WebView2 lays out subframes at the host zoom. Exercise the real renderer
    // before introducing any WebKit-specific restyling of a hidden frame.
    private static async Task ExerciseFrameZoom(TabPage page, CancellationToken token)
    {
        page.SetZoom(1);
        await page.Execute("""
            (() => {
                document.head.replaceChildren();
                document.body.replaceChildren();
                window.scrollTo(0, 0);
                const css = document.createElement('style');
                css.textContent = 'body{margin:0;background:white} iframe{display:block;width:180px;height:48px;border:0}';
                document.head.append(css);
                const frames = [];
                function add(id, hidden, inside, sheet) {
                    const wrapper = document.createElement('div'), frame = document.createElement('iframe');
                    frame.id = id;
                    frame.srcdoc = '<!doctype html><body style="margin:0"><div id="box" style="width:100px;background:#00ff00"></div>';
                    frame.onload = () => {
                        const doc = frame.contentDocument;
                        if (!doc.getElementById('box')) return;
                        const style = doc.createElement('style');
                        style.textContent = '#box{height:40px}';
                        doc.head.append(style);
                        if (sheet) {
                            const custom = new frame.contentWindow.CSSStyleSheet();
                            custom.replaceSync('#box{height:41px}');
                            doc.adoptedStyleSheets = [custom];
                        }
                        frame.ready = true;
                    };
                    if (hidden) (inside ? wrapper : frame).style.display = 'none';
                    wrapper.append(frame);
                    document.body.append(wrapper);
                    frames.push([frame, wrapper, sheet]);
                }
                add('seen', false, false, false);
                add('hidden', true, false, false);
                add('inside', true, true, false);
                add('own', true, false, true);
                window.frameZoom = {
                    add: i => add('late' + i, true, false, false),
                    loaded: () => frames.every(([frame]) => frame.ready),
                    show: () => frames.forEach(([frame, wrapper]) => {
                        wrapper.style.removeProperty('display');
                        frame.style.removeProperty('display');
                    }),
                    hide: () => frames.forEach(([frame, wrapper]) => {
                        if (frame.id !== 'seen') (frame.id === 'inside' ? wrapper : frame).style.display = 'none';
                    }),
                    right: ratio => Math.abs(devicePixelRatio - ratio) < .02 && frames.every(([frame, wrapper, sheet]) => {
                        const doc = frame.contentDocument, box = doc.getElementById('box')?.getBoundingClientRect();
                        return box && Math.abs(box.width - 100) < 1 && Math.abs(box.height - (sheet ? 41 : 40)) < 1 &&
                            Math.abs(frame.contentWindow.devicePixelRatio - ratio) < .02 &&
                            doc.adoptedStyleSheets.length === (sheet ? 1 : 0);
                    })
                };
            })()
            """);
        await Settled("frameZoom.loaded()");
        var baseline = double.Parse((await page.Execute("devicePixelRatio"))!, CultureInfo.InvariantCulture);
        var index = 0;
        foreach (var scale in new[] { 1, 1.1, 1.25, 1.5, .9, .8, .5, 1 })
        {
            await page.Execute("frameZoom.hide()");
            page.SetZoom(scale);
            await page.Execute($"frameZoom.add({index++})");
            await Settled("frameZoom.loaded()");
            await page.Execute("frameZoom.show()");
            var ratio = baseline * scale;
            await Settled("frameZoom.right(" + ratio.ToString("R", CultureInfo.InvariantCulture) + ")");
            if (scale is 1.1 or .9)
            {
                // Check the pixels as well as CSS geometry at both sides of 100%.
                var expected = 100 * ratio;
                var width = 0;
                for (var attempt = 0; attempt < 8; attempt++)
                {
                    await Task.Delay(35, token);
                    width = await DrawnWidth(page, ratio, token);
                    if (Math.Abs(width - expected) < 2) break;
                }
                Check(Math.Abs(width - expected) < 2,
                    $"The frame's 100 CSS pixel box is drawn at the page zoom. Expected {expected}, found {width}.");
            }
        }

        async Task Settled(string condition)
        {
            for (var n = 0; n < 60; n++)
            {
                if (await page.Execute(condition) == "true") return;
                await Task.Delay(25, token);
            }
            throw new InvalidOperationException("The frame never reached " + condition);
        }

        static async Task<int> DrawnWidth(TabPage page, double ratio, CancellationToken token)
        {
            using var stream = new MemoryStream();
            await page.Core!.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, stream).WaitAsync(token);
            stream.Position = 0;
            var input = BitmapFrame.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
            var image = new FormatConvertedBitmap(input, PixelFormats.Bgra32, null, 0);
            var row = new byte[image.PixelWidth * 4];
            // Sample the frame that started hidden. The initially visible
            // sibling sits 48 CSS pixels above it.
            image.CopyPixels(new Int32Rect(0, (int)Math.Round(58 * ratio), image.PixelWidth, 1), row, row.Length, 0);
            var width = 0;
            for (var x = 0; x < row.Length; x += 4)
                if (row[x] < 80 && row[x + 1] > 170 && row[x + 2] < 80) width++;
            return width;
        }
    }
}
