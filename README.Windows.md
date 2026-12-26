# Search 1.0.30 for Windows

Search for Windows uses a native C# and WPF frame with the Microsoft Edge WebView2 Evergreen Runtime. The port uses macOS release `v1.0.30` (`da77e742`) for feature and visual reference. The red, yellow and green lights close, minimize and maximize or restore the window. They turn vertically with the icons-only sidebar. Hover over the green light on Windows 11 for Snap Layouts. In full screen, green exits full screen and yellow is disabled.

Search uses locally installed SF Pro Text, SF Pro Display and SF Mono when available. The Windows app includes [Inter and Inter Display 4.1](https://github.com/rsms/inter/releases/tag/v4.1) for PCs without SF Pro. The files are embedded in Search, with the [SIL Open Font License](Sources/Search/Fonts/Inter-LICENSE.txt) in the Fonts folder. The app does not install fonts on your system. Windows may synthesize a missing weight when only some faces are installed.

Press **Alt+F** or right-click the empty title area to open the Search menu. The sidebar footer shows Bookmarks on a fresh profile. Its other buttons appear as you add profiles and extensions or use spaces and downloads.

The first launch opens **Welcome**. Bring in bookmarks and history, choose the sidebar or tab strip, and review Windows shortcuts and default browser settings. Compare the colored icons or letters in both layout previews. **Set Up Like Arc** applies a preset immediately. **Undo** restores your earlier choices. **Skip** keeps your current choices. To run setup again, choose **Welcome…** from the tray menu.

A fresh profile uses the system light or dark palette. With the sidebar visible, pages open in a rounded card. In **Settings → Appearance**, choose **As a card** or **Edge to edge** and set **Tabs show** to **Site icons** (the default) or **Letters**. A tab can still show a letter while a site's icon is unavailable. Spaces and Home themes can add colour.

Drag the sidebar edge inward past 96 pixels to switch to icons. Pull it out 24 pixels to restore titles, press **Ctrl+S** to recover the previous width, or double-click the edge to reset it. In **Appearance → Advanced → The column**, you can disable narrowing or add navigation to the narrow strip. Choose **Icons only** under **Appearance** to keep navigation visible. The active icon's close button appears after half a second. You can put it in the center for immediate access or add corner buttons to background tabs. Pins are excluded.

In **Appearance**, turn on **Loading line along the page's top** to follow the active page while it opens. The line uses WebView2 navigation milestones and fades when the document is ready. This option starts off.

In **Appearance → Advanced → Motion**, choose whether downloads animate, space changes use a quicker spring, or Search skips animations. **Reduce animations** also disables the press effect on space buttons. The scrollbar option is in **Advanced → Window**.

In **Appearance → Advanced → Buttons**, choose which navigation and footer buttons to show. With tabs across the top, **Tabs across the top** controls the navigation position and bar height.

The standard browser window has a minimum size of 640 × 420 logical pixels, capped by the available work area. In a short icon column, scroll the tools above the space menu to reach extra buttons.

The browser window has a one-device-pixel outline and its own exterior shadow. Its 17.5-point corners follow the page card’s 9.5-point radius plus the 8-point gap. **Edge to edge** uses the page background for the column and adds a divider. Full-screen and maximized windows have square corners. Floating video retains its own Windows frame.

### Glass and page colors

Turn on **Settings → Appearance → Window → Glass** to blur the desktop behind the tabs and frame. Glass starts off and pauses in full screen. High contrast and turning off Windows transparency effects keep the window opaque. **Frosted** uses Windows blur. **Liquid** uses a lighter tint, a highlight and a rim to approximate the Mac appearance.

- **Pages on the glass** appears under Glass. Enable it to let the blur show through transparent areas of websites. A site with an opaque background looks the same.
- With Spaces enabled, open a space’s **Color…** menu to adjust **Transparency** and **Grain**. The two sliders apply to every space.
- With Spaces disabled, adjust **Transparency** under Glass and **Grain** under **Advanced Appearance → Window**. The defaults are 50% transparency and 20% grain.

With **Darken pages that stay light** enabled, Search adapts light pages to a dark window. Use **Ctrl+Shift+D** for the current site and **Ctrl+Alt+Shift+D** to pause or resume everywhere. Private overrides last for the current document.

## Run

Extract the Windows archive and open `Search.exe`. The x64 and ARM64 archives include the .NET runtime. Install the [WebView2 Evergreen Runtime](https://developer.microsoft.com/microsoft-edge/webview2/#download) if Windows does not already have it. The app supports Windows 10 version 2004 or later and Windows 11.

Right-click **Search** in the Windows notification area and choose **Settings**. The settings open in a browser tab with the same categories available through **Ctrl+,**. The tray menu also opens windows, private tabs, bookmarks, history, and downloads. **Exit Search** closes the tray application. Enable **Confirm before exiting Search** in General to ask before quitting from the tray or with **Ctrl+Q**. Search always warns if downloads are still running. **Cancel** is the default, and **Esc** keeps Search open.

Click the small info button beside a setting to read more without leaving the page. Click again to collapse the explanation. Search results put built-in actions such as **Tab groups** and **Pins in every space** under **Always on, nothing to set**.

In **Appearance**, **Menu bar over the page in full screen** lets the command strip slide over the page when you move to the top edge. With the option off, Search makes room above the page for the commands. A website playing full-screen video keeps its own controls.

In **Browsing**, **Correct spelling as you type** controls whether editors can use automatic corrections. **Show inline predictions** opens the Windows typing settings. The available suggestions depend on Windows, the keyboard and the page.

In **Passwords**, turn on **Suggest strong passwords**, then right-click an eligible empty new-password field on an HTTPS registration form. Search offers a generated password for that form. WebView2 and extensions manage their own autofill.

To save a login in Search, open a regular HTTPS tab and choose **Manage saved login for this site…** from the main menu. You can save, replace or remove one login per profile and exact site origin. Search protects it using your Windows account. Focus an empty password box on a sign-in form that submits to the same origin and choose **Fill saved login**. You still submit the form yourself.

**Passwords → Require Windows Hello to fill Search logins** requires Windows 11 with Hello configured. A successful check lasts up to one minute in that window. Locking Windows, suspending the computer or disabling the setting clears the approval. If verification is unavailable, Search leaves the form empty. The setting governs only Search-managed logins.

**Passwords → Offer codes from Messages** enables **Paste copied verification code**. Copy a six-digit code or a message with a single clearly labeled numeric code from Phone Link or another messaging app. In a regular HTTPS tab, right-click the empty verification field. Search checks the field again before reading the clipboard. It cannot verify the source of clipboard text. The field must be a single input marked for one-time codes in the main document.

Spaces in the same profile share their web data by default. From the spaces menu, choose **New space with separate sign-ins…** to start with a separate store. Open **Spaces & Pins → Shared sign-ins → Manage sites…** and choose a site to share within this profile. Search uses the current space's cookies when present, then the main store or another space with that site. Changes, including sign-out, can take a few seconds to reach open spaces. Other site storage stays separate. Private tabs never participate. Turning sharing off leaves existing sign-ins in place.

**About → Updates** reports which update service is available for this installation. A packaged installation can use the Microsoft Store or check a configured App Installer source. The portable ZIP has no automatic update feed. Download a new archive to update a portable installation.

**About → Let coding agents use Search** enables a local MCP connection until you turn it off or quit Search. Select **Copy command** and configure your MCP client to launch the copied command over stdio. Keep a regular Search window visible. One local client can use the tools `open`, `read`, `back`, `forward` and `stop`. The client has a separate browsing window. Review the full HTTPS destination before opening it and the exact text before sharing it. Check the preview for private information. Search never grants access to your existing tabs. Use **Stop Agent** in the window, browser menu or tray, or press **Ctrl+Alt+Shift+.** to disconnect.

**About → Allow local test plans** lets you review and run a JSON file in a temporary WebView2 profile. Each plan requires approval. The two built-in pages are isolated from your tabs and accounts. For example, save this as `navigation.json` and choose **Review plan…**.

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

In **Appearance**, choose **Light**, **Dark** or **Auto**. Auto follows Windows. The picture controls also set tab placement and whether the page sits in a rounded card or reaches the window edge.

**Appearance → Tabs show** switches between **Letters** and **Site icons**. New profiles use site icons. Turning them on updates open tabs without reloading pages. With the address bar visible, choose **Sidebar** or **Above the page** for side tabs, or **Small** or **Medium** for the top bar.

Double-click a group or folder heading, or focus it and press **F2**, to edit its name. Enter saves the name and Escape cancels the edit.

**Spaces & Pins → Set Up Like Arc** puts tabs on the left and enables spaces, pinned rows, site retention, a floating new tab, automatic tab closure, video floating, swipe-to-close and link previews. Your existing timer and Peek shortcut take precedence. Choose **Undo** to restore the previous settings.

With several profiles open, **Spaces & Pins → Profiles** shows each profile’s spaces. Rename a profile, switch to another one or use the arrows to change the order in the link chooser. **Send links to a space** lets you add a site rule and choose where unmatched external links go.

Under **Spaces & Pins**, turn on **Profiles in one window** to switch between profiles with the space controls. Each profile keeps its own WebView2 storage and its pages stay open while you switch. Turning the option off separates the windows again.

Under **Tabs**, **Same tabs in every window** shares regular web tabs between windows in the same space and profile. Enable **Move the page to the window you're using** to bring a live page over with its navigation history and unsaved state. Private pages stay separate.

In **General**, open **Advanced** to import or export spaces and settings. Search also finds these controls while Advanced is collapsed. Choose a trusted shared folder to sync selected preferences, bookmarks, spaces and pins. Anyone with access to that folder can read and change the synced data.

**Privacy → Proxy** accepts a manual HTTP or SOCKS5 server. Exit Search from the tray and reopen it to apply changes. Extensions are paused while this proxy is active. Proxy authentication, PAC and private-only routes remain unavailable.

Under **Extensions**, expand **Site access and compatibility** to review requested hosts and exclusions. Disabling an extension affects the whole profile. WebView2 does not provide the same per-site controls as Search on macOS.

Enable developer tools in **About** and open the Search menu on a regular web page. **Device Toolbar** emulates a screen size, pixel ratio, orientation and touch input. **Lighthouse** runs local checks on the current document. Its results cover a subset of the full audit.

**Privacy** can let a site ask to read a MIDI keyboard after a click or keypress. This is off by default. Access is input only. Private tabs, embedded frames, MIDI output and system-exclusive messages are excluded. The tests use a simulated input device.

**What's New** lists the releases. Turn off **Show a note after updates** to skip the update prompt. **Ctrl+Shift+F** opens a feedback draft in your configured email handler. You review and send it. The two optional sign-up forms in **About** contact Search only when you press the submit button. Search remembers successful choices without storing the address.

Search stores Windows browser data in `%LOCALAPPDATA%\Search` by default. Launch with `--data-dir "D:\path\to\Search"` to use an independent data directory.

On a fresh install, web links from other apps open in a small window. Press **Escape** to close it or **Ctrl+O** to move its page into Search. Within a profile the live page keeps its history and form state. Moving to a different profile opens the address in a new browsing session. Change the default under **Browsing** and enable **Go to a tab that has the page** to reuse matching pages.

Hold **Ctrl** and press **Tab** to show open tabs and small windows. While the switcher is open, use **Ctrl+W** to close a selection, **Ctrl+R** to reload, **Ctrl+M** to mute, or **Ctrl+O** to bring a small window into Search.

Under **General → Downloads**, you can set a default folder for the current profile and override it for one space. Resetting the space folder restores the profile default. Private downloads leave your remembered save location alone.

In **Spaces & Pins**, **Pins keep their site** opens links to other sites in a Peek and returns a closed pin to its original address. Turn it off to resume the last page in the pin. The separate option to open links from pins in a new tab takes precedence.

To open the address field over another app, turn on **Open the address field from any app** under **Keyboard & Mouse**, then choose a **Launcher key**. Search suggests **Ctrl+Shift+Space**. Escape dismisses the field. Enter opens a page or selects its existing tab, and Shift+Enter uses your alternate engine if set. **Also with Search in front** keeps the shortcut active in the browser. **Open in a small window** also enables it there.

In **General**, select **Email links open in** to use your Windows mail app, Gmail, Outlook.com, Fastmail or Proton Mail. With a webmail service chosen, use **Make Search open email links** to open Windows Default Apps. Windows asks you to choose the handler. Opening a mail link prepares a draft.

History and Archived Tabs update across windows in the same profile. Search keeps the filter, scroll position and any selections that still exist. You can clear a time range from History. Clearing history also releases cached site icons while open tabs retain the icons they display.

Search checks for ongoing calls and camera, microphone and screen sharing activity before putting a page to sleep or automatically closing it. These checks cover embedded frames too.

Under **General**, choose a trusted folder to sync bookmarks, spaces, pins and supported settings between devices. Anyone with access to the folder can read and modify these files. Test with a separate folder before connecting existing data from another platform.

Under **Tabs**, turn on **Tabs dragged out open in a window without pins**. Use **Hide Pins in This Window** or **Show Pins in This Window** from the Search menu. Tabs moved to a new window keep the live page.

**Ctrl+Shift+I** opens the docked Web Inspector, **Ctrl+Alt+J** opens the console and **Ctrl+Alt+C** picks an element. **F12** opens the Chromium tools. Appearance controls inspector colors and dark mode.

**Try HTTPS first** upgrades eligible web addresses entered in Search. A refused connection can retry the original HTTP address. Certificate errors stay on the HTTPS error page. **Notice Wi-Fi sign-ins** uses Windows connectivity status and opens the sign-in page only when asked.

## Build and test

Install the .NET 8 SDK and WebView2 Evergreen Runtime. Open `Search.Windows.sln` in Visual Studio or run the commands below from the repository root.

```powershell
dotnet build Search.Windows.sln
.\Tests\test-windows.ps1 -Smoke
.\build-windows.ps1 -Runtime win-x64
.\build-windows.ps1 -Runtime win-arm64
```

Builds, test runs, and zip archives are written under `build/windows`. The smoke test uses an isolated WebView2 profile, a loopback fixture server, and an interactive Windows desktop session.

The C# files are beside the corresponding Swift files in `Sources/Search`. The app icon is under `Icon`, and the Windows regressions are alongside the existing address, history, session, and extension tests under `Tests`.

## Tabs and filtering

With automatic hiding off, open **Appearance → Advanced → The column** and turn on **Ctrl+S makes the column icons only**, then **Opened icons as one pill per tab** for a separate title, close button and speaker area on each expanded row. The window controls stay stacked on the sidebar.

On supported Windows 11 precision touchpads, hold a horizontal swipe to choose a page from history. **Keyboard & Mouse** controls the picker and haptic taps. **Tabs** controls whether swiping back from a link's first page closes that tab.

Use **Ctrl+Alt+Shift+I** or the site card to toggle **Developer Mode** for a host. The address overlay offers reload and cache controls. **About** sets the default for local sites. **F12** opens the inspector when Chromium developer tools are enabled.

Use **When Search opens** in **Spaces & Pins** to continue where you left off or start on a New Tab page. The fresh start keeps pins, named tabs, groups and complete split views. When you reopen the last window in the same session, **Ctrl+Shift+T** restores the loose tabs together. The picker requires session storage under **General**.

Under **Tabs**, **Tidy tab titles** shortens long titles locally. Search still matches the original title. **Copy as Markdown Link** and new-tab tiles use the full title or your chosen name. **Show GitHub pull request status on tabs** reads the page header for open, draft, merged and closed pull requests.

Search uses thin scrollbars over lists, menus and panels. In **Appearance → Advanced → Window**, enable **Fade scroll bars when scrolling stops** to hide idle scrollbars in Search and on webpages. With fading off, webpages keep their own scrollbars. Components inside a page’s shadow DOM can also keep their own scrollbars. Windows high contrast uses the system controls for native scrollbars.

In **Spaces & Pins**, turn on **Every space side by side** to browse the tabs in each space, move a tab or group between spaces, and rearrange spaces. Enable **Search's own pages beside the spaces** to keep the overview visible while using Settings, Bookmarks, History, Downloads or Archived Tabs.

Right-click a tab and choose **Open in Side Panel** to keep a website beside the page. The panel uses the current space's sign-in store. Its saved sites are available from the **Side Panel** menu. **Appearance** controls both toolbars. Private tabs hide the panel.

Set **Translation language** in **Browsing**, then right-click a page and choose **Translate Page**. WebView2 needs a local model for the language pair. Search reports unavailable models and keeps the original page. You can stop translation and restore the original text at any time.

Turn on **Snappier space switches** in **Appearance** for a faster transition when you click a space or use a shortcut. Precision scrolling keeps its normal response. **Reduce animations** skips the transition.

Press **Ctrl+S** to fold the sidebar. Move the pointer to the edge to see tabs over the page. Under **Appearance**, you can limit the reveal to the keyboard, show a rounded card, choose square corners while folded, or enable sliding. Windows animation preferences and **Reduce animations** affect the transition.

Choose **Put Tab to Sleep** in a tab menu or assign it a shortcut. Adjust idle time, exceptions, memory on hover and automatic closing in **Tabs**. Search keeps pages awake for active transfers and unsaved edits. Sleeping uses WebView2 suspension. **Archived Tabs** holds up to 500 recent automatically closed pages per profile for 30 days. Spaces with their own sign-ins have separate visit histories. **Clear history** for one such space keeps Archive and Recently Closed. Clearing **All Spaces** also clears the profile’s archive and recently closed entries.

Under **Browsing → Advanced**, the **Capture, Hide Elements, page scripts and Find** section also lets you copy captures without saving a file and center matches while finding text. Search for a setting to reach it directly.

Press **Ctrl+Shift+H** and select an element to hide it. Alt-click matches similar elements. Use **Ctrl+Z** to undo and **Ctrl+Shift+U** to review hidden elements. Enable **Move and resize with Hide Elements** in **Browsing → Advanced** to reposition page elements. Private pages apply regular saved rules and keep new picks only for the current document.

Middle-click or Ctrl-click a link to open it in the background. With the column folded, click **Opened in a new tab** to go straight to it. **Appearance** lets you turn off that notice. Enable **Load background tabs when you go to them** in **Tabs** to wait until selection before loading ordinary links. Ctrl+Shift-click opens in front. Hover over a link to see its destination in the page corner.

Press **Ctrl+Alt+N** to add a blank page beside the current one. Press it again to separate the pages. To split existing tabs, Ctrl-click or Shift-click two to four tabs, then press **Ctrl+Alt+N**. A pin paired with an ordinary tab leaves a copy at home.

**Ctrl+Z** can undo the most recent split change, including adding a pane, separating a group or resizing it. An untouched blank pane closes on undo. If you type a draft or navigate in the new pane, Search keeps it open.

Drag a split divider to set the width of each page. It snaps near the midpoint. Double-click the divider to even its two neighbors. Choose **Even Out** for all panes, or **Undo Resize** to restore their previous widths. A narrow window temporarily shows the focused pane and restores the others when there is room. Under **Appearance**, put the address bar above the page and keep it visible to enable **A toolbar on each page in Split View**. Search Settings for **Controls over a page in Split View** to enable the move, separate and close buttons on hover. **Splits side by side in the column** puts the pages on one row.

Turn on **Your own style for a site** under **Browsing** and use **Edit Site Style** in the site menu to preview CSS as you type. Private tabs can display saved styles. To change one, open the editor in a regular tab.

**Run your own page scripts** is off by default. In **Browsing → Advanced**, use **Open Folder** to add trusted JavaScript files, choose **Reload** and revisit the page. Scripts can read and modify matching pages. Search skips private pages and reports files it cannot load.

Tap **Ctrl+Tab** to return to the last tab. Hold **Ctrl** to see up to ten cards in the current space, plus any small preview windows for that profile. Use the arrow keys to move around, **Ctrl+W** to close, **Ctrl+R** to reload, **Ctrl+M** to mute and **Ctrl+O** to keep a small window. Release **Ctrl** to select or press **Escape** to cancel. In **Tabs**, you can prefer the newest link opened in the background or omit pinned tabs.

The main menu has **Previous Visited Tab** and **Next Visited Tab**. Assign keys in **Keyboard & Mouse** to walk through your tab history without a panel. Enable **Show tab numbers while Ctrl is held** in **Tabs** to see shortcut numbers over tabs and spaces. **Ctrl+9** selects the last tab. A split or a folded group with open pages counts once.

Use **Ctrl++**, **Ctrl+-** or **Ctrl+0** to change a site's zoom or return to the default under **Browsing**. The keypad works too. Search remembers regular zoom choices by exact hostname. A private page can change zoom for the current document.

**F11** toggles the browser window's full-screen mode. **Appearance** controls the page card and window buttons in full screen. Under **Browsing**, choose whether a full-screen video should fill the window or move into a separate window so you can keep browsing. **Press Esc twice to leave full screen** adds a confirmation step.

With spaces enabled, turn on **Ask which space for links from other apps** under **Spaces & Pins** to choose where an incoming link opens. Site rules and matching open tabs take priority. Use the arrow keys or a number to choose a space. **Always** makes a site rule. Clearing a profile’s history clears its remembered choices.

**Send Global Privacy Control** adds the signal to requests including worker fetches and download retries. The tested WebView2 runtime exposes the signal to page JavaScript, but worker JavaScript can still see an unset value. Tracking parameter removal uses a fixed list on Windows.

Under **Privacy**, **Stop trackers following you between sites** requests Strict tracking prevention from WebView2. Regular profiles use Balanced protection by default and private profiles always request Strict. **Clear cookies** signs out the selected profile without clearing its local storage. Restoring tabs after a full exit may require signing in again.

Under **Tabs**, a blank tab can show up to 16 bookmarks from your Home folder. Choose **Your sites on a new tab** to use up to 12 editable shortcuts in their place. Drag to reorder sites or right-click to change a name or address. Each profile keeps its own list and small site icons. **Themes** previews a color, gradient or local image behind the field. Adjust the field position, size and transparency, or extend the background behind the tab bar. Removing a picture deletes Search’s copy and leaves the original in place.

On a new installation, **Shift-click** opens a link in a peek. **Ctrl+L**, Back, Forward and Reload work on the page in front. **Escape** closes the address field first, then dismisses one peek at a time. Open the page as a tab or beside its opener to keep the live page. In **Browsing**, turn on **Peek stays with its tab** to return to a stack later, and **Mission Control for peeks** to pick a page from the overview. **Keyboard & Mouse** can also open a link beside the current page with **Alt-click**.

With reopening enabled, **Ctrl+Z** can undo a tab close, a move into a folder or group, or a split edit. **Ctrl+Shift+T** reopens from history. To navigate with **Backspace** and **Shift+Backspace** outside text fields, turn on **Keyboard & Mouse → Backspace goes back**.

Turn on **Single-key navigation** under **Keyboard & Mouse** to use **J** and **K** for next and previous tabs, **D** to close, **V** to toggle Split View, and **/** or **Space** to start a search. These shortcuts leave text entry alone. This section also controls Tab navigation, middle-button scrolling and smooth wheel scrolling.

Press **Ctrl+F** to find text on the page. Use **Ctrl+G** or **F3** to move forward and hold **Shift** to move back. **Browsing** includes **Center matches when finding**.

Choose **Capture…** from the main menu to click an element, drag a rectangle, or capture the visible area or whole page. Press **Escape** to cancel. Search copies the PNG and saves a timestamped file in the download folder. Turn on **Copy captures only** under **Browsing** to skip the file. You can assign a shortcut under **Keyboard & Mouse**.

**Spaces & Pins** can send links to a space by site. Turn on **Spaces** and **Send links to a space**, then add a domain and choose its destination. The most specific domain wins. Ctrl-click, middle-click, and new-tab links use the destination profile. **Everything else from other apps** sets a fallback for external links. Private links, addresses you type and same-tab navigation stay where they started.

**Tabs** controls where Ctrl+T puts new tabs, whether to reuse an empty tab, and how Ctrl-clicked links join groups. Typed drafts stay with their blank tabs until you navigate or close them. **Keyboard & Mouse** can make Escape stop an in-progress navigation.

Enter an absolute local file path or a path beginning with `~/` in the address field or launcher. Search checks for a file when you press Enter. An active site search still takes precedence. Entering a link such as `ssh://host` asks Windows to open it when a handler is installed.

Use the wheel over a long top row to scroll its tabs. Over a shorter row it switches spaces. Over the sidebar, a horizontal wheel switches spaces and a vertical wheel scrolls tabs. The back and forward mouse buttons switch spaces over either tab layout.

**Tabs** controls whether a site can open a sized pop-up in its own window. The blocked pop-up icon keeps up to five requests for that tab. Open a web address once or allow future pop-ups from that site. In a private tab, the exception expires when the tab closes.

**Privacy** lists site permissions and pop-up exceptions. Reset one camera, microphone, location or notification decision at a time, or reset the current profile. A permission card offers **Allow once**. Leaving the tab or pressing Escape dismisses the request.

In **Spaces & Pins**, **New tab in a floating field** lets you type over a page before creating a tab. Escape saves an unfinished draft for the next Ctrl+T. Ctrl+Enter opens what you typed in a separate tab. You can center the floating field on the window and raise the field on empty tabs independently.

Under **Appearance**, turn on **Always show the address bar** to choose how Ctrl+L and a click open it. Search uses Windows ICU to display international domains that pass the script and lookalike checks. Copying an entire unedited address preserves the original ASCII hostname, port and path. Copying part of the address keeps the selected text.

The floating Ctrl+T field starts with **Open blank tab** and up to three recent places. Turn on **Ctrl+T finds your open tabs** to switch to matching pages and pins. Up clears a selection at the top. **Bookmarks after places you've been** changes the order of local results. **Enter takes the top suggestion** selects a matching place as you type.

With **Address bar commands** enabled, type a whole command such as `downloads` and press Enter. To find a menu item or Settings page, type word prefixes such as `bar bookm` or `appear` and choose the matching row. An extension with a popup or panel can appear by name or button label from two letters. Private tabs omit extension actions.

Type the start of a site name or shortcut, then press Tab to search that site. Escape removes the site and keeps your words. In **Browsing**, add a **Site shortcut** such as `yt` with `www.youtube.com/results?search_query=%s`. You can also type the shortcut followed by a space and a query.

The eight built-in search engines include Qwant. Custom engines accept `%s` or `{searchTerms}`. Suggestions are off by default. When enabled, eligible words go to the configured HTTPS suggestion service. Private tabs, addresses, local paths and queries directed to other sites stay out of these requests.

With history enabled, visiting a site's HTTPS homepage in a regular tab in the default profile can add its OpenSearch description. Search checks the site of each redirect and the search destination. It keeps up to 40 learned sites and forgets them when you clear history.

Use **Ctrl+Shift+N** for a private tab. Under **Tabs**, turn on **New tabs are private** to make that the default, or **Open private tabs in a separate window** to keep one private window per profile. Its last tab closes the window. Search excludes private windows from saved sessions and opens Settings in a regular window.

In **Privacy**, use **Sites it's off for** to pause Shield for a domain and its subdomains. Turn on **Use my own filters** to enter one rule per line or subscribe to an HTTPS list. Search supports a subset of Adblock Plus and uBlock Origin syntax, including network and element rules, exceptions, and fixed local responses for same-origin requests. Unsupported rules are counted as skipped. Custom exceptions apply only to your filters.

Search checks subscribed lists daily without sending browser cookies and keeps the last successful copy when a download fails. **Update now** retries immediately. Settings imports ask for separate permission before subscribing to any new lists.

## Bookmarks and history

Press **Ctrl+Shift+B** to save or edit a page and **Ctrl+Alt+B** to manage bookmarks. The manager can save all regular tabs into a folder, including multiple copies of a page. An empty bookmark name shows the icon on the bar. **Appearance** lets you show the bar above the page, only on new tabs or in the sidebar. Sidebar folders expand in place. The **»** menu holds bookmarks that do not fit above the page.

Middle-click a bookmark to open a background tab. Middle-click a folder to open its immediate sites. Right-click a folder to open those sites as a named group. Right-click a bookmark to open a private tab, a new window or Split View.

**Import** adds browser bookmark HTML or the bookmark HTML inside a Safari ZIP. Choose **Restore** to replace the current list from a file or return to an earlier copy. Search keeps up to five recovery copies per profile. **Settings** can import a folder of bookmark exports, Chromium bookmarks, Firefox and Zen places databases, Zen session backups, Arc, Ardia, Yab and unencrypted Dia exports. Encrypted Dia data still needs the originating Mac.

Press **Ctrl+Y** to search history and reopen closed tabs or windows. Use Ctrl and Shift to select entries. You can export or import Search history JSON, clear a time range or choose a start date and time. Search keeps up to 12 recent tab actions per profile in a window and 25 closed window snapshots. Private pages are excluded.

**Ctrl+W** can put a grouped page away until you select it again. Under **Tabs**, choose whether it closes the page on the first press, closes the tab behind the address field or closes a window with its last page. Right-click a tab to close the ones above, below or around it. **Ctrl+Shift+T** reopens a batch together with its groups and splits.

**Import History** can read multiple files together, including Chromium History databases, Firefox and Zen places.sqlite, Safari and Orion history databases, and JSON or ZIP exports. For browser databases, Search keeps up to 3,000 recent visits across the selected files.

## Media and Markdown

Press **Ctrl+Shift+P** to float a video. Under **Browsing**, choose Search’s own resizable window or system picture-in-picture. Search’s window has a compact view and can return you to the original tab and space. Turn off automatic floating for an individual site in its site menu. The Google Meet option uses a live view of the existing call page.

Press **Ctrl+Shift+R** for reading mode. Use its controls for text size and appearance. **Read the site's own Markdown** in **Browsing** allows Search to request a same-origin Markdown version when you enter reading mode. If no suitable copy is available, Search uses the article on the page.

**Appearance** controls the background player and the optional Spotify row. **Browsing** includes autoplay choices and video shortcuts. Space toggles playback and the arrow keys seek five seconds on supported media. WebView2 can still decline autoplay. **Keyboard & Mouse** can keep media keys on a paused tab. Desktop tests use real HTML media and a simulated Spotify session. Physical media keys and a live Spotify session need separate testing.

Open a local Markdown file to preview it, then choose **Edit**. A wide pane shows the preview alongside the source. **Ctrl+S** saves edits and **Ctrl+Shift+S** saves a copy. Remote Markdown remains read-only at the original address. Local preview images use Windows image codecs and stay isolated from the network. The preview limit is 5 MiB or 50,000 lines. Overwriting an existing document uses Transactional NTFS. If the file changed or the volume does not support transactions, keep the draft and use **Save As** with a new filename.

## Batch Swift conversion

Run this from the checkout on the Work drive with Python 3.10 or later and the .NET 8 SDK. The converter reads the v1.0.30 release tree by default, including its tests. It writes a mirrored C# candidate tree and a per-file `report.json` into a fresh output directory.

```powershell
$tools = (New-Item -ItemType Directory -Force build/windows/swift-tools).FullName
$env:TEMP = $env:TMP = $tools
python -m venv (Join-Path $tools 'venv')
$python = Join-Path $tools 'venv/Scripts/python.exe'
& $python -m pip install --no-cache-dir -r scripts/swift_transpile_requirements.txt
$output = Join-Path $tools ([Guid]::NewGuid().ToString('N'))
& $python scripts/swift_transpile.py --output $output --compile
```

Pass Swift paths or patterns to select a batch. For dependent candidates, use `--compile-together` and add any required assemblies with `--reference`. The report records conversion gaps, Apple framework dependencies, and Roslyn diagnostics.

Generated `*.candidate.cs` drafts stay local. The optional `--place-candidates` flag writes them beside the originals. After validating the behavior, promote the reviewed code to a normal `.cs` implementation, include it in the appropriate Windows project, and record the Windows test evidence in the parity audit.

The Windows builds also include reviewed `*.generated.cs` files. `scripts/windows_regressions.py` translates selected XCTest classes into executable xUnit cases against Search.Core. It checks every test method in each selected class and fails on unsupported syntax or an unexpected omission. Native desktop checks cover the explicitly excluded AppKit cases. `scripts/windows_tables.py` generates address commands, alternative menu keywords, page requirements, Arc and Zen icon mappings, built-in site searches, engine names, search URLs and suggestion endpoints from the pinned Swift release.

The application compiles selected Swift methods and constants through `scripts/windows_bindings.py`. These include sidebar widths, drag thresholds and menu labels, bookmark bar overflow, wheel input, space transitions, tab strip scrolling, settings and list widths, full-screen titles and the HTTP sign-in host check. Generated tables also include history data and media scripts. The test generator compiles 230 cases from 46 release fixtures, including all 34 Markdown parser tests. Windows CI rebuilds these translations in memory and rejects any mismatch.

Run the following checks after changing a translation. Omit `--check` to regenerate the approved outputs.

```powershell
python scripts/windows_regressions.py --check
python scripts/windows_bindings.py --check
python scripts/windows_tables.py --check
python -m unittest discover -s scripts -p test_swift_transpile.py
```

The build also compiles values from the original Swift declarations in `*.constants.cs`. The generator checks the owner type, field name and literal before emitting a constant. These files supply the limits for history, Find, Home tiles, the tab switcher, link choices, engine suggestions and page captures.

## Port coverage

Pinned links use an offline copy of the [Public Suffix List](https://publicsuffix.org/list/public_suffix_list.dat) to distinguish sites. The Windows archive includes the list in source form under the [Mozilla Public License 2.0](https://mozilla.org/MPL/2.0/).

The [Swift parity audit](WINDOWS-PARITY.md) tracks every v1.0.30 Swift file and setting alongside the user-facing feature register.

- Sidebar and top tabs, native caption commands, icons-only controls, tab groups, pins and pin folders, private tabs, spaces and profiles, up to four split panes, tab suspension, and session restoration.
- In-tab searchable settings, customizable keyboard shortcuts, the Windows notification area, default browser registration, and independent browser data directories.
- History, searchable bookmarks and bookmark HTML import/export, Arc sidebar and current Zen session import, downloads, link peeks, site permissions, per-site styles and hidden elements, network and cosmetic content blocking, reading mode, and WebView2 developer tools.
- Downloads can open in a tab, a floating list, or the side panel. General settings control the destination, whether to prompt each time, whether to remember a space's last folder, repeat warnings, the toolbar button, row icons, transfer speed, and new images from the Windows Screenshots folder. Active transfers support pause, resume, and cancel.
- Local Markdown preview and editing, read-only previews for Markdown served as Markdown or plain text, built-in address commands, and import/export for supported settings in the Search v1 settings format.
- Optional Ctrl-wheel zoom for pages and Markdown previews, and manual scroll restoration for pages returning from the back-forward cache.
- **General** imports Search spaces from v1 JSON and exports spaces as Search JSON or nested bookmarks HTML. The first imported profile merges into the current profile. Other profiles are matched by name or created with separate WebView2 storage. Imported pages wait for selection.
- **Spaces & Pins** has a space icon picker, six gradient presets, custom colors, eight directions, four strengths, and grain. Escape cancels a preview. Turn on individual space buttons, colored dots, a heading, or the option to swap the space and tab number shortcuts.
- Right-click a regular web tab and choose **Pin in every space** to share it within that profile. **Use the same tab across spaces** carries its live page between spaces in one window.
- Drag a tab into the pin grid or onto a folder, or choose **Pin as row** from its menu. Dragging a split onto the grid keeps its panes together. **Appearance** controls square size and corners. **Spaces & Pins** has listed tiles, a slash for rows away from home, and options for opening links and closing rows.
- **Ctrl+W** closes a pinned page and keeps its home. **Delete pin** removes it. With **Ctrl-click on a pin opens a new tab** enabled, Ctrl-clicking a pin away from home moves its running page to a loose tab and restores the pin. At home, the copy opens in the background. Press a pin's number twice to return to the last tab unless **Number shortcuts always stay on the tab** is on.
- Hover over a pin for its title, unread count and last visible page image. **Spaces & Pins** can also show cards for ordinary tabs and a list for folded folders and groups. Private pages have no preview image. The speaker on a tab or pin toggles mute without selecting it. **Appearance** controls unread badges.
- Right-click **New tab** for a new folder or live folder. Folders can be nested five levels deep. Drag a heading into another folder or use its menu to change the color or move it to another space in the same profile. **Delete Folder** promotes its contents one level. **Delete Folder and Pins** removes the contents too. **Ctrl+Shift+T** reopens the removed pages together.
- For a live folder, enter a website or an RSS or Atom URL. Search checks for new posts on launch and every 30 minutes while pinned folders are enabled. The last 12 posts stay available after a failed refresh. Feed requests use a separate HTTP client with cookies disabled. JSON exports include feed addresses and cached links. Importing these links creates ordinary pins, so importing a file alone does not subscribe to a feed.
- WebView2 profile password saving and form fill, signed Chrome Web Store package installation, and unpacked extension management. Ctrl+Alt+E opens the profile's extension menu. Pin actions to the toolbar or address field, open their popups, or dock their side panels and options. Popup sizing uses the v1.0.30 measurement script. Extension compatibility depends on WebView2's supported Chromium APIs. Picture-in-picture uses Chromium's available video support.
- Remaining v1.0.30 parity includes the complete upstream test suite, legacy browser import formats, multi-account credential and passkey workflows, dynamic extension APIs and native host integration, the full set of agent tools, Search's separate developer packages, translation and other advanced browser settings, and a Windows update and signing service. Windows uses local profiles in place of iCloud, and WPF renders the frame and tabs.

The Windows keyboard defaults use **Ctrl** for macOS **Command**. **Ctrl+Alt+1–9** switches spaces, **Ctrl+1–9** selects tabs, **F11** toggles fullscreen, and **F12** opens the Chromium developer tools. Edit the assignments under **Keyboard & Mouse**.
