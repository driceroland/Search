"""Run after ./build.sh debug to exercise WebKit's page menu in an isolated profile.

It opens real right-click menus on the screen (linkmenu): not for a run that must stay hidden.
"""
import json
import tempfile
import time
from pathlib import Path

import split_view as sv

sv.use("extension-menu-icons")
# Use the same startup budget and polling interval as extension_load_failure.py.
STARTUP_SECONDS = 30
POLL_SECONDS = 0.25
ICON = {"16": "icon.svg"}


def install(root, name, commands, version=2, **fields):
    folder = root / name
    folder.mkdir()
    (folder / "icon.svg").write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><circle cx="8" cy="8" r="7" fill="blue"/></svg>')
    manifest = {
        "manifest_version": version, "name": name, "version": "1.0", "description": "Menu test",
        "permissions": ["contextMenus"], **fields
    }
    if version == 3:
        manifest["background"] = {"service_worker": "background.js"}
        manifest["host_permissions"] = ["http://127.0.0.1/*"]
    else:
        manifest["background"] = {"scripts": ["background.js"], "persistent": True}
        manifest["permissions"].append("http://127.0.0.1/*")
    (folder / "manifest.json").write_text(json.dumps(manifest))
    (folder / "background.js").write_text(
        f"chrome.contextMenus.onClicked.addListener(info => chrome.tabs.create({{url:'{sv.BASE}/{name}/'+info.menuItemId}}));\n"
        f"for (const props of {json.dumps(commands)}) chrome.contextMenus.create({{contexts:['all'], ...props}});")
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})


def wait_for(read, ready):
    deadline = time.monotonic() + STARTUP_SECONDS
    while True:
        value = read()
        if ready(value):
            return value
        if time.monotonic() >= deadline:
            raise AssertionError(value)
        time.sleep(POLL_SECONDS)


def main():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        try:
            sv.setup()
            sv.launch()
            install(root, "Grouped", [{"id": "a", "title": "First"}, {"id": "b", "title": "Second"}], icons=ICON)
            install(root, "Single", [{"id": "save", "title": "Only action"}], version=3, icons=ICON)
            install(root, "Mixed", [{"id": "save", "title": "Mixed sizes"}], icons={**ICON, "bogus": "icon.svg"})
            install(root, "Toolbar", [{"id": "a", "title": "Toolbar action"}], version=3, action={"default_icon": "icon.svg"})
            install(root, "Legacy", [{"id": "a", "title": "Legacy action"}], browser_action={"default_icon": ICON})
            install(root, "Other", [{"id": "parent", "title": "Single"},
                                    {"id": "child", "parentId": "parent", "title": "From Other"}])
            wait_for(lambda: sv.cmd({"do": "extensions"})["extensions"],
                     lambda entries: len(entries) == len(list(root.iterdir())) and all(e["loaded"] for e in entries))
            tab = sv.page("icons")
            sv.sp("select", id=tab)
            sv.ev(tab, """document.body.innerHTML = '<a href="/target" style="display:block;line-height:120px;">link</a>'; true""")

            def menu(pick=""):
                return sv.cmd({"do": "linkmenu", "id": tab, "x": 60, "y": 60, "pick": pick})

            # WebKit can report a loaded extension before its background script registers
            # commands, leaving them out of the first menu.
            singles = ["Only action", "Mixed sizes", "Toolbar action", "Legacy action"]
            expected = ["Grouped › First | Second", "Single › From Other", *singles]
            result = wait_for(menu, lambda r: all(title in r["menu"] for title in expected))
            for title in expected:
                assert result["menu"].count(title) == 1, result["menu"]
            for title in ["Grouped", *singles]:
                assert title in result["icons"], result
            assert "Single" not in result["icons"], result
            menu("Mixed sizes")
            wait_for(lambda: [t["url"] for t in sv.sp("state")["tabs"]],
                     lambda urls: urls.count(f"{sv.BASE}/Mixed/save") == 1)
            print("Menu icons, extension attribution and click delivery passed.")
        finally:
            sv.finish()


if __name__ == "__main__":
    main()
