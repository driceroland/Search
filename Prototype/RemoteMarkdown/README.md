# Open remote Markdown links in a read-only preview

Open a link to a `.md` report and its headings, tables and code appear in the tab, including when the site requires sign-in. Markdown previews are now on by default for both links and local files. Only local files offer **Edit** and **Save**.

Prefer the source? Turn off **Settings → General → Advanced → Downloads and local files → Preview Markdown files**. If you already turned off the switch from [#2286](https://github.com/driceroland/Search/pull/2286), it stays off.

### Same survey, same signed-in URL

Both builds opened the same link in a 960-point window. Upstream, even with Markdown previews turned on, shows the pipes around `Alder | 2.4 m | Gravel`. On a fresh profile with this change, those values appear in the Station, Depth and Bottom columns.

| Upstream `258ef5bf` | With this change |
| --- | --- |
| [![The signed-in survey as Markdown source, including table delimiters.](upstream.png)](upstream.png) | [![The same survey with a three-row station table and no editor toolbar.](preview.png)](preview.png) |

[The same table in a 700-point dark window](preview-narrow-dark.png).

### Why sign-in works

Search formats the text WebKit already received. In the [packaged-app test](../../Tests/remote_markdown.py), opening the report directly gets a `401`. Following a link that sets a session cookie and redirects to that report gets one `200`. Drawing the table makes no second request for the report.

The [response check](../../Sources/Search/RemoteMarkdown.swift) accepts successful HTTP(S) Markdown responses, or plain text at a `.md` or `.markdown` path. A sign-in page returned as HTML keeps its own layout. Attachments keep their download behavior. Documents over 5 MiB or 50,000 lines stay as text.

### Verification

- **21/21 packaged comparison checks** passed across upstream and this change. The test checks the final URL and query, absence of the Markdown Save As command, raw text after turning the switch off and reloading, and visible survey text in all three PNGs.
- **70/70 local Markdown checks** passed, including preview and edit, save, and unsaved changes.
- **117/118 focused Swift tests** passed. `SettingsIndexTests.testHalfAsLong` was the only failure. On this Mac, both untouched upstream and this branch counted 114 rows with Advanced open, against a limit of 112.

<details>
<summary>Reproduce on macOS</summary>

Tested on Apple silicon, macOS 27.2.1, with Swift 6.4.2 and an ad-hoc signed debug app. The sign-in test uses a disposable browser profile and a loopback HTTP server. It does not use a real account.

```sh
SEARCH_DEV=1 SEARCH_SIGN_IDENTITY=- ./build.sh debug
codesign --verify --strict build/Search.app
python3 -B Tests/remote_markdown.py
python3 -B Tests/local_markdown.py
swift test --filter 'Markdown|ReaderTwinTests|SettingsIndexTests|FollowFileTests'
```

For the side-by-side comparison, also build `258ef5bf` in a separate worktree and pass `--control-app /path/to/upstream/build/Search.app` to `Tests/remote_markdown.py`. It runs both apps against the same server. Captures, OCR text and individual check results are under `.build/RemoteMarkdown/`.

</details>
