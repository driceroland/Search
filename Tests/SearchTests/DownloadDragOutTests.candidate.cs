// Generated from Tests/SearchTests/DownloadDragOutTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DownloadDragOutTests
{
    private Uri folder;

    private LocalPageServer server;

    private Keep finished(string name, string text = "downloaded words")
    {
        var @file = folder.appendingPathComponent(name);
        new Data(text.utf8).write(to: @file);
        return new Keep(name: name, from: "example.com", path: @file.path, date: DateTimeOffset.UtcNow);
    }

    [global::Xunit.Fact]
    public void testOneWhoseFileHasGoneCarriesNothing()
    {
        var keep = finished("gone.txt");
        FileManager.@default.removeItem(at: keep.url);
        global::Xunit.Assert.Null(keep.dragged);
    }

    private static readonly string page = "<!doctype html><html><head><style>\nhtml, body { margin: 0; height: 800px; }\n#zone { position: absolute; top: 0; left: 0; width: 1000px; height: 400px; }\n#pick { position: absolute; top: 500px; left: 0; width: 1000px; height: 300px; }\n</style></head><body>\n<div id=\"zone\"></div><input id=\"pick\" type=\"file\">\n<script>\nconst zone = document.getElementById('zone');\nzone.addEventListener('dragover', e => e.preventDefault());\nzone.addEventListener('drop', async e => {\n  e.preventDefault();\n  const f = e.dataTransfer.files[0];\n  window.dropped = f ? f.name + ':' + await f.text() : 'empty';\n});\ndocument.getElementById('pick').addEventListener('change', async e => {\n  const f = e.target.files[0];\n  window.picked = f ? f.name + ':' + await f.text() : 'empty';\n});\n</script></body></html>";

    private List<AnyObject> holding = new List<AnyObject> {  };

    private sealed class Loaded : NSObject, WKNavigationDelegate
    {
        private CheckedContinuation<void, Error>? continuation;

        private bool done = false;

        public async Task wait()
        {
            if (done)
            {
                return;
            }
            await withCheckedThrowingContinuation((__swiftArg2_0) => { this.continuation = __swiftArg2_0; });
        }

        public void webView(WKWebView webView, WKNavigation didFinish)
        {
            done = true;
            continuation?.resume();
            continuation = null;
        }

        public void webView(WKWebView webView, WKNavigation didFail, Error withError)
        {
            done = true;
            continuation?.resume(throwing: withError);
            continuation = null;
        }
    }

    private sealed class FakeDrag : NSObject, NSDraggingInfo
    {
        public readonly NSPasteboard board;

        public readonly NSPoint point;

        public FakeDrag(NSPasteboard board, NSWindow? window, NSPoint at)
        {
            this.board = board;
            this.window = window;
            this.point = at;
        }

        public NSWindow? draggingDestinationWindow
        {
            get
            {
                return window;
            }
        }

        public NSPoint draggingLocation
        {
            get
            {
                return point;
            }
        }

        public NSPoint draggedImageLocation
        {
            get
            {
                return point;
            }
        }

        public NSImage? draggedImage
        {
            get
            {
                return null;
            }
        }

        public NSPasteboard draggingPasteboard
        {
            get
            {
                return board;
            }
        }

        public Any? draggingSource
        {
            get
            {
                return null;
            }
        }

        public long draggingSequenceNumber
        {
            get
            {
                return 4242;
            }
        }

        public void slideDraggedImage(NSPoint to)
        {
        }

        public NSDraggingFormation draggingFormation = NSDraggingFormation.@default;

        public bool animatesToDestination = false;

        public long numberOfValidItemsForDrop = 1;

        public void resetSpringLoading()
        {
        }
    }
}
