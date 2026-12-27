# Search for Windows

A small, fast, quiet web browser for Windows. This fork brings [Office Commun](https://officecommun.com)’s Search 1.0.30 to Windows with C# and WebView2.

![Search with its tabs down the left in the original Mac version](.github/screenshot.png)

**[Build for Windows →](#building-it)** · Windows 10 version 2004 or later and Windows 11 · x64 and ARM64

Already have the ZIP? Extract the whole folder and open `Search.exe`. Search uses the [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) and [WebView2 Evergreen Runtime](https://developer.microsoft.com/en-us/microsoft-edge/webview2/#download) installed on your PC. If either is missing, install the version for your processor.

---

## What it is

A row of tabs down the left or across the top, and the page. Press `Ctrl+L` to type an address or a few words. Press `Ctrl+S` to fold the sidebar away when you want the whole window for the page.

On first launch, **Welcome** lets you bring over bookmarks and history, choose where tabs go and try **Set Up Like Arc**. You can undo that preset or skip setup. To return to it later, right-click Search in the Windows notification area and choose **Welcome…**.

Press `Alt+F` for the Search menu or `Ctrl+,` for Settings. The tray menu also opens Settings, bookmarks, history, downloads and private tabs. Choose **Exit Search** there to close the app.

## What it does

- **One field.** Search completes addresses from your history. Turn on **Settings › Browsing › Suggestions from your search engine** for live suggestions. Set a second engine for `Shift+Enter` if you use two.
- **Tabs that stay out of the way.** Drag a tab into the pin grid. By default, pins show site icons. Choose **Letters** under **Appearance › Tabs show** to see initials instead. `Ctrl+K` finds an open tab by name.
- **A narrow sidebar.** Drag the column inward for an icon strip. Back, Forward and Reload stack below the traffic lights. Older Windows profiles get these controls back once. To hide them, turn off **Back, forward and reload in the strip** in Settings. When the address bar is above the page, its navigation buttons stay there.
- **Move a tab between windows.** Drag an unpinned tab outside Search to open it in a new window. Drop it back among the tabs of another window using the same sign-ins and privacy mode.
- **Reading progress.** Turn on **Appearance › Show how far you've read** to fill the active tab as you scroll. It starts off.
- **High-refresh displays.** Under **General › Pages at 120 Hz**, choose **On power** or **Always** to let WebView2 present every available frame. The default is **Never**. The actual frame rate depends on your display and PC.
- **Keep an important site running.** Enable **Keep selected sites awake** in **Settings › Tabs**. Open the site card with `Ctrl+I` and choose **Keep this site awake**. Other tabs can sleep when idle.
- **Up to four pages side by side.** Press `Ctrl+Alt+N` to open a blank pane beside the current page. To use pages you already have open, Ctrl-click two to four tabs first. Drag a divider to resize the panes or double-click it to give both sides equal room.
- **Spaces and profiles.** Give each project its own tabs, pins and color. Spaces in one profile normally share sign-ins. Choose **New space with separate sign-ins…** when you need two accounts on the same site.
- **Reading mode.** `Ctrl+Shift+R` puts the article on its own with controls for type size and appearance. Open a local Markdown file with `Ctrl+O` to read or edit it.
- **Hide a distraction.** Press `Ctrl+Shift+H`, then click a banner or panel. Search remembers what you hid on that site. Press `Ctrl+Shift+U` to review it.
- **Built-in blocking.** Shield blocks requests to known trackers and ad networks. It starts on. You can pause it for one site or add your own filters under **Privacy**.
- **Video that follows you.** `Ctrl+Shift+P` floats a video above other windows. Choose Search’s own resizable player or picture-in-picture under **Browsing**.
- **Saved sign-ins.** On a regular HTTPS page, choose **Manage saved login for this site…** from the Search menu. Search keeps one login per profile and site origin. Choose **Fill saved login** in an empty password field. On Windows 11 you can require Windows Hello before filling.
- **Verification codes.** Enable **Passwords › Offer codes from Messages**. Copy a code from Phone Link or another messaging app, then right-click an eligible one-time-code field and choose **Paste copied verification code**.
- **Light, dark or Windows’ own setting.** Pages open in a rounded card by default. Choose **Edge to edge** in **Appearance** to remove the gap. Turn on **Glass** to blur the desktop behind the tabs and frame.
- **A background for new tabs.** Choose a solid color, a gradient or your own picture under **Themes**. A fresh profile starts with a plain background.
- **Bookmarks, history and downloads.** Each has a searchable view. Press `Ctrl+Alt+B`, `Ctrl+Y` or `Ctrl+Shift+J`. Downloads can open in a floating list, a side panel or a tab.
- **Extensions.** In **Settings › Extensions**, choose **Add extension…** to open the Chrome Web Store. Open a listing and choose **Add to Search**, or load an unpacked folder from Settings. Press `Ctrl+Alt+E` to open the extensions menu. Compatibility depends on which Chromium APIs WebView2 supports.

## What it doesn't do

- You don’t need a Search account. Optional folder sync uses a folder you choose and manage.
- The portable ZIP doesn’t update itself. To update, exit Search from the tray, extract the new package into its own folder and start the new `Search.exe`. Your browser data lives separately.
- Some features are still in progress. The [Windows parity report](WINDOWS-PARITY.md) lists what works, what has been tested and what remains partial.

## Privacy, concretely

By default, Search keeps its data under `%LOCALAPPDATA%\Search`. To start with an independent data folder, run `.\Search.exe --data-dir "D:\Search-Test"` from the extracted folder in PowerShell.

| What | Where it is | Who can access it |
| --- | --- | --- |
| Saved Search logins | `SavedLogins\`, protected with Windows Data Protection for the current user | Search uses your Windows account to unlock these files. Its optional Hello check applies to Search’s fill command. WebView2 and extensions manage their own autofill. |
| History, bookmarks, open tabs and preferences | Local JSON files, including `library-*.json`, `session.json` and `preferences.json` | Anyone with read access to that data folder. |
| Cookies and site storage | Profiles inside `WebView2\` | Sites use their own storage. You can opt to share a site’s sign-in cookies across spaces in the same profile. |
| Extensions | Store packages under `Extensions\`, unpacked extensions in the folders you chose, and extension data in WebView2 | Extensions can access pages and data within their granted permissions. |
| Folder sync | The folder you select under **General › Sync devices through a folder** | People and devices with access to that folder can read and change synced settings, bookmarks, pins and spaces. Choose a trusted folder. |
| Search suggestions | Off by default. When enabled, eligible partial queries leave Search as you type in regular tabs. | Your chosen engine’s suggestions service. |
| Verification codes | The Windows clipboard | Search reads the copied code when you choose the paste command. It doesn’t read your conversations. |
| News by email | Search sends your email address, signup screen and processor architecture to Search’s mailing service when you join. It includes your beta request if you select that option. | Office Commun receives the signup. Search saves the signup status locally. |

A **private tab** (`Ctrl+Shift+N`) uses WebView2 InPrivate browsing. Search leaves private tabs out of saved sessions and browsing history. Files you download stay on disk. Under **Tabs**, you can choose to open private tabs in a separate window.

## Keyboard

These are the Windows defaults. To change a command or assign one that starts without a shortcut, open **Settings › Keyboard & Mouse › Shortcuts**.

| Action | Shortcut |
| --- | --- |
| Search menu · Settings · Exit Search | `Alt+F` · `Ctrl+,` · `Ctrl+Q` |
| New window · Close window · Full screen | `Ctrl+N` · `Ctrl+Shift+W` · `F11` |
| New tab · New private tab · Close tab · Reopen closed tab | `Ctrl+T` · `Ctrl+Shift+N` · `Ctrl+W` · `Ctrl+Shift+T` |
| Focus the address · Switch tab by name · Duplicate tab | `Ctrl+L` · `Ctrl+K` · `Ctrl+D` |
| Next or previous tab in the switcher | `Ctrl+Tab` · `Ctrl+Shift+Tab` |
| Previous or next tab by position | `Ctrl+Shift+[` · `Ctrl+Shift+]` |
| Select a tab · Select a space when Spaces is on | `Ctrl+1` through `Ctrl+9` · `Ctrl+Alt+1` through `Ctrl+Alt+9` |
| Back · Forward | `Alt+Left` or `Ctrl+[` · `Alt+Right` or `Ctrl+]` |
| Reload · Reload from origin | `Ctrl+R` · `Ctrl+Alt+R` |
| Move tabs to the side or top · Fold or show tabs | `Ctrl+Shift+S` · `Ctrl+S` |
| Split or separate tabs · Focus previous or next pane | `Ctrl+Alt+N` · `Ctrl+Alt+Left` · `Ctrl+Alt+Right` |
| Bookmark this page · Show bookmarks | `Ctrl+Shift+B` · `Ctrl+Alt+B` |
| History · Downloads · Passwords · Extensions | `Ctrl+Y` · `Ctrl+Shift+J` · `Ctrl+Alt+L` · `Ctrl+Alt+E` |
| Copy address · Copy clean link · Paste and go | `Ctrl+Shift+C` · `Ctrl+Alt+Shift+C` · `Ctrl+Shift+V` |
| Site card · Reading mode · Float video | `Ctrl+I` · `Ctrl+Shift+R` · `Ctrl+Shift+P` |
| Hide elements · Review hidden elements | `Ctrl+Shift+H` · `Ctrl+Shift+U` |
| Darken this site · Pause darkening everywhere | `Ctrl+Shift+D` · `Ctrl+Alt+Shift+D` |
| Find · Next match · Previous match | `Ctrl+F` · `Ctrl+G` · `Ctrl+Shift+G` |
| Open file · Print | `Ctrl+O` · `Ctrl+P` |
| Zoom in · Zoom out · Actual size | `Ctrl+=` · `Ctrl+-` · `Ctrl+0` |
| Web Inspector · Console · Inspect element | `Ctrl+Shift+I` · `Ctrl+Alt+J` · `Ctrl+Alt+C` |
| Developer Mode for this site · Chromium developer tools | `Ctrl+Alt+Shift+I` · `F12` |
| Send feedback | `Ctrl+Shift+F` |

Hold Ctrl while pressing Tab to keep the switcher open. While it’s open, `Ctrl+W` closes the selection, `Ctrl+R` reloads it and `Ctrl+M` toggles mute. Release Ctrl to switch. On a page, Tab moves between links and form fields.

In Split View, `Ctrl+W` closes the focused page. Press `Ctrl+Alt+N` again to separate the panes and keep the pages open. `Ctrl+Z` can undo the last split or resize.

Under **Keyboard & Mouse**, turn on **Peek at a link** and Shift-click a link to preview it. You can change the modifier there. To bring up the address field from another app, enable **Open the address field from any app** and choose a **Launcher key**.

**Spaces & Pins** lets you swap the space and tab number shortcuts. The darkening shortcuts require **Darken pages that stay light**. With Find open, `F3` and `Shift+F3` also step through matches. While editing local Markdown, `Ctrl+S` saves the file and `Ctrl+Shift+S` opens Save As.

---

## For developers

### Why the source is here

You can see how Search handles the pages you visit, build a copy with your own changes and check it against the release. The Windows implementation lives in [Sources/Search](https://github.com/amichyrpi/Search/tree/next/Sources/Search), with the C# files beside their upstream counterparts. The [test suite](https://github.com/amichyrpi/Search/tree/next/Tests) follows the same layout.

### Building it

Install the [.NET 8 SDK](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) and the [WebView2 Evergreen Runtime](https://developer.microsoft.com/en-us/microsoft-edge/webview2/#download). Open `Search.Windows.sln` in Visual Studio or run these commands from the repository root in PowerShell.

```powershell
dotnet build Search.Windows.sln
dotnet run --project Sources/Search/Search.Windows.csproj -- --data-dir "$PWD\build\windows\dev-profile"
```

The second command opens a separate development profile. Omit the `--data-dir` argument to use the usual Search data folder.

To make a portable ZIP, choose the command for your processor.

```powershell
.\build-windows.ps1 -Runtime win-x64
.\build-windows.ps1 -Runtime win-arm64
```

The archives are in `build\windows\`. Both ZIPs use the installed runtimes. They include the WebView2 loader and API libraries. Fonts come from Windows or your installed font collection.

### How it's put together

- **C# and WPF** draw the window, sidebar, tab strip, settings and panels. `Design.cs` defines the shared colors and controls. `Shortcuts.cs` contains the keyboard defaults.
- **WebView2** hosts pages. Search restores the tab list first and creates web views as you visit tabs. Profiles keep their own website data.
- **Shield** checks requests against blocking rules. **Hide Elements** remembers selectors for each site and reapplies them when a page opens.
- **Extensions** run in WebView2. `Crx.cs` checks the downloaded package before Search unpacks it. You can also load a local extension folder and reload it after edits.
- **Local data** goes through `Store.cs`. `Session.cs` describes windows, spaces and tabs. `PasswordProof.Windows.cs` handles saved Search logins and Windows Hello checks.

### Testing it without closing it

Run the unit tests from PowerShell. Add `-Smoke` for the desktop tests, which open the browser with a separate data folder and serve test pages over loopback. The desktop tests require an interactive Windows session.

```powershell
.\Tests\test-windows.ps1
.\Tests\test-windows.ps1 -Smoke
```

For a small navigation test, enable **Settings › About › Allow local test plans**. Choose **Review plan…**, review the steps and approve the run. Search uses a temporary WebView2 profile and two built-in pages. Here’s a plan you can save as `navigation.json`.

```json
{
  "steps": [
    {"op":"open","fixture":"first"},
    {"op":"assertTitle","title":"First test page"},
    {"op":"open","fixture":"second"},
    {"op":"wait","ms":200},
    {"op":"back"},
    {"op":"assertUrl","url":"search-test://fixtures/first"},
    {"op":"forward"},
    {"op":"assertTitle","title":"Second test page"}
  ]
}
```

To use a coding agent, turn on **Settings › About › Let coding agents use Search** and choose **Copy command**. Configure your MCP client to run that command over stdio. Keep a regular Search window visible. The agent gets a separate window. You review each destination and the text to share. Choose **Stop Agent** or press `Ctrl+Alt+Shift+.` to disconnect.

### Contributing

For a bug report, include your Windows version, processor architecture, WebView2 version and steps to reproduce it. For a change, add a regression test beside the affected feature. Use `python scripts/windows_parity.py --check` to check the coverage tables against their recorded evidence. Report security issues privately through the repository’s Security tab.

### License

The code is available under the [MIT license](LICENSE). Office Commun owns the Search name and app icon. Please rename your fork and use your own icon before distributing it.

The Windows package includes a copy of the [Public Suffix List](https://publicsuffix.org/list/public_suffix_list.dat) under the [Mozilla Public License 2.0](https://mozilla.org/MPL/2.0/).
