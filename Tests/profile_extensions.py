#!/usr/bin/env python3
"""Run after ./build.sh debug. Exercise two live Search windows and real MV3 workers.
A separate app identity keeps all WebKit stores local to this test.
"""
import json
import shutil
import subprocess
import time
import uuid
from pathlib import Path

import split_view as sv

sv.use("profile-ext")
bundle = "com.officecommun.search.profileprobe." + uuid.uuid4().hex
work = sv.ROOT / "build" / bundle
fixture = work / "fixture"
setting = "profiles.extensions"


def copy_app():
    app = work / "Search.app"
    shutil.copytree(sv.APP, app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {bundle}",
                    str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(sv.ROOT / "Search.entitlements"),
                    "--deep", str(app)], check=True, capture_output=True)
    sv.APP = str(app)
    sv.WEBKIT = str(Path.home() / "Library/WebKit" / bundle)
    fixture.mkdir()
    (fixture / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": "Profile witness", "version": "1",
        "permissions": ["storage", "tabs"], "host_permissions": ["http://127.0.0.1/*"],
        "background": {"service_worker": "worker.js"},
        "content_scripts": [{"matches": ["http://127.0.0.1/*"], "js": ["content.js"]}],
    }))
    (fixture / "content.js").write_text("""
document.documentElement.dataset.started = "yes";
browser.runtime.sendMessage(location.pathname.slice(1)).then(value => {
    document.documentElement.dataset.answer = JSON.stringify(value);
});
""")
    (fixture / "worker.js").write_text("""
browser.runtime.onMessage.addListener(async name => {
    const {owner} = await browser.storage.local.get("owner");
    if (!owner) await browser.storage.local.set({owner: name});
    const tabs = await browser.tabs.query({});
    return {owner: owner || name, urls: tabs.map(tab => tab.url).filter(Boolean)};
});
""")


def wait(read):
    end = time.monotonic() + 25
    while time.monotonic() < end:
        result = read()
        if result:
            return result
        time.sleep(.2)
    raise AssertionError(f"timeout, last result {result}")


def cmd(profile, verb, **fields):
    windows = sv.cmd({"do": "windows"})["windows"]
    assert not any(w["shown"] for w in windows)
    window = next(i for i, w in enumerate(windows, 1) if w["profile"] == profile)
    return sv.cmd({"do": verb, "window": window, **fields})


def extensions(profile):
    return cmd(profile, "extensions")["extensions"]


def loaded(profile):
    return wait(lambda: next((x for x in extensions(profile) if x["loaded"]), None))["id"]


def visit(profile, owner, hidden=None):
    page = cmd(profile, "open", url=f"{sv.BASE}/{profile}")["id"]
    def eval_js(js):
        return cmd(profile, "eval", id=page, js=js).get("value")
    wait(lambda: eval_js("document.readyState === 'complete' && location.pathname") == "/" + profile)
    if owner is None:
        time.sleep(.5)
        assert not eval_js("!!document.documentElement.dataset.started")
    else:
        value = json.loads(wait(lambda: eval_js("document.documentElement.dataset.answer || ''")))
        assert value["owner"] == owner, value
        assert f"{sv.BASE}/{profile}" in value["urls"], value
        if hidden:
            assert f"{sv.BASE}/{hidden}" not in value["urls"], value
    print("ok", profile, "storage owner", owner, "hidden", hidden, flush=True)


def restart(on):
    result = sv.cmd({"do": "settings", "set": setting, "value": on, "find": "separate extensions"})
    assert result["values"][setting] == on and result["found"]
    sv.quit()
    sv.launch()
    if not any(w["profile"] == "Work" for w in sv.cmd({"do": "windows"})["windows"]):
        sv.cmd({"do": "profile", "action": "window", "name": "Work"})
    wait(lambda: len(sv.cmd({"do": "windows"})["windows"]) == 2)


def main():
    copy_app()
    sv.setup(spaces=True)
    sv.launch()
    assert not sv.cmd({"do": "settings", "find": "extensions"})["values"][setting]
    sv.cmd({"do": "profile", "action": "new", "name": "Work"})
    sv.cmd({"do": "profile", "action": "window", "name": "Work"})
    cmd("Personal", "ext-folder", path=str(fixture), yes=True)
    ext = loaded("Personal")
    visit("Personal", "Personal")
    visit("Work", "Personal")
    restart(True)
    assert loaded("Personal") == ext and not extensions("Work")
    visit("Work", None)
    visit("Personal", "Personal", "Work")
    cmd("Work", "ext-folder", path=str(fixture), yes=True)
    assert loaded("Work") == ext
    visit("Work", "Work", "Personal")
    visit("Personal", "Personal", "Work")
    cmd("Work", "ext-private", id=ext, on=True)
    assert extensions("Work")[0]["private"] and not extensions("Personal")[0]["private"]
    assert cmd("Work", "ext-sites", id=ext, mode="click")["mode"] == "click"
    assert cmd("Personal", "ext-sites", id=ext)["mode"] == "all"
    cmd("Work", "ext-enable", id=ext, on=False)
    visit("Work", None)
    visit("Personal", "Personal", "Work")
    restart(False)
    assert loaded("Work") == ext
    visit("Work", "Personal")
    restart(True)
    assert not extensions("Work")[0]["enabled"] and not extensions("Work")[0]["loaded"]
    cmd("Work", "ext-enable", id=ext, on=True)
    assert loaded("Work") == ext and extensions("Work")[0]["private"]
    assert cmd("Work", "ext-sites", id=ext)["mode"] == "click"
    assert cmd("Personal", "ext-sites", id=ext)["mode"] == "all"
    visit("Work", None)
    cmd("Work", "ext-sites", id=ext, mode="all")
    visit("Work", "Work", "Personal")
    cmd("Work", "ext-remove", id=ext)
    assert not extensions("Work") and loaded("Personal") == ext
    sv.cmd({"do": "profile", "action": "delete", "name": "Work"})
    visit("Personal", "Personal", "Work")


if __name__ == "__main__":
    try:
        main()
    finally:
        sv.finish()
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / bundle, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
