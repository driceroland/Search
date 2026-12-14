# A local response for two blocked ChatGPT requests

Use [chatgpt-telemetry.user.js](chatgpt-telemetry.user.js) only if you already block these requests and see repeated failures for them in Web Inspector. Nothing in this directory runs as part of Search.

Some filter lists include both a block and a redirect to an empty JSON response. Shield can apply the block and skip the unsupported redirect. A blocked fetch rejects its promise, so a client that retries on failure can keep trying.

This example gives two types of POST request a local HTTP 200 response containing `{}` instead. No request body is read or saved. It only wraps `window.fetch` in the top document at `https://chatgpt.com`.

- The exact path `/ces/v1/rgstr` with a query starting with `?k=client-`
- The exact path `/ces/statsc/flush`

**The script works independently of Shield.** It handles those requests even when you pause Shield or remove a subscription. It cannot tell which rules are active. It does not cover workers, frames, XMLHttpRequest or sendBeacon. The site can change its endpoints or how it handles responses.

## Try it

1. Review the file. In Settings › Browsing › Pages, find **Run your own page scripts** and choose **Open Folder**.
2. Copy just the JavaScript file there. Check the other scripts in the folder before enabling the switch, since it applies to the entire folder.
3. Turn on **Run your own page scripts**, choose **Reload** to rescan the folder, then open ChatGPT in a new regular tab. The script runs at document start. A page already open keeps its current behavior.
4. In Web Inspector compare the failures for those two paths. Other requests, including conversation traffic, should still use the original fetch function.

To undo, remove this file from the Scripts folder and choose **Reload**. Use a fresh document after saving any work in the old one.
