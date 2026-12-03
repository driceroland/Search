#!/usr/bin/env python3
"""Single-key shortcuts through the app's key queue in an isolated Search profile.

Build with ./build.sh debug and run python3 Tests/modern_keys.py.
"""
import time

import split_view as sv

sv.use("modern-keys")
codes = {"j": 38, "k": 40, "d": 2, "z": 6, "x": 7, "f": 3, "c": 8, "n": 45, "t": 17, "v": 9,
         " ": 49, "/": 44, "[": 33, "↑": 126, "↓": 125, "Escape": 53}


def press(key, *, repeat=False, sheet=False):
    chars = {"↑": "\uf700", "↓": "\uf701", "Escape": "\x1b"}.get(key, key)
    mods = ["arrow"] if key in ("↑", "↓") else []
    if repeat:
        mods.append("repeat")
    return sv.cmd({"do": "press", "code": codes[key], "chars": chars, "mods": mods, "sheet": sheet})["active"]


def setting(on):
    sv.cmd({"do": "settings", "set": "keys.singleNavigation", "value": on})


def test_turning_off_on_a_restored_page(tab):
    previous = sv.ev(tab, "location.href")
    sv.cmd({"do": "go", "id": tab, "url": f"{sv.BASE}/next"})
    sv.cmd({"do": "wait", "id": tab})
    sv.cmd({"do": "key", "id": tab, "text": "g"})
    press("[")
    sv.cmd({"do": "wait", "id": tab})
    assert sv.ev(tab, "location.href") == previous
    setting(False)
    sv.cmd({"do": "key", "id": tab, "text": ""})
    sv.ev(tab, 'window.lastPageKey = ""; document.addEventListener("keydown", e => lastPageKey = e.key); true')
    assert press("d") == tab, "a restored document must drop its old shortcuts"
    assert sv.ev(tab, "lastPageKey") == "d", "the first D after switching off belongs to the restored page"


def test_controls(tab):
    sv.ev(tab, """document.body.innerHTML = `
      <form><input id="input"><textarea id="area"></textarea><button type="button" id="button">Push</button>
      <select id="list"><option>First</option><option>Second</option></select></form>
      <div contenteditable id="editor"></div><div role="textbox" tabindex="0" id="widget"></div><div id="host"></div><iframe id="frame" sandbox="allow-scripts"></iframe>`;
      const shadow = host.attachShadow({mode:"closed"}).appendChild(document.createElement("input"));
      widget.onkeydown = e => { widget.textContent += e.key; };
      let controlKey;
      document.addEventListener("keydown", e => {
        controlKey = e.target.id + " " + e.key;
        if (e.target === list) e.preventDefault();
      });
      frame.srcdoc = '<input id="inner"><script>onmessage=()=>{inner.focus();parent.postMessage(document.activeElement.id,"*")};oninput=()=>parent.postMessage(inner.value,"*");<\\/script>';
      let framed = ""; onmessage = e => { if (e.source === frame.contentWindow) framed = e.data; };
      true""")
    for control, value in [("input", "value"), ("area", "value"), ("shadow", "value"), ("editor", "textContent"), ("widget", "textContent")]:
        sv.ev(tab, f"{control}.focus(); true")
        for char in "jkdv":
            assert press(char) == tab, control
        contents = sv.ev(tab, f"{control}.{value}")
        assert contents == "jkdv", (control, contents, sv.ev(tab, "document.activeElement.outerHTML"))
    sv.ev(tab, 'frame.focus(); frame.contentWindow.postMessage("focus", "*"); true')
    for _ in range(30):
        if sv.ev(tab, "framed") == "inner":
            break
        time.sleep(.05)
    assert sv.ev(tab, "framed") == "inner", "iframe input must have focus before typing"
    for char in "jkdv":
        assert press(char) == tab, "cross-origin iframe"
    assert sv.ev(tab, "framed") == "jkdv", (sv.ev(tab, "framed"), sv.ev(tab, "document.activeElement.id"))
    sv.ev(tab, "button.focus(); true")
    assert press(" ") == tab and sv.ev(tab, "controlKey") == "button  ", sv.ev(tab, "controlKey")
    sv.ev(tab, "list.focus(); true")
    assert press("↓") == tab and sv.ev(tab, "controlKey") == "list ArrowDown", sv.ev(tab, "controlKey")
    sv.ev(tab, "list.blur(); document.designMode='on'; true")
    assert press("d") == tab, "designMode document"
    sv.ev(tab, "document.designMode='off'; document.activeElement.blur(); true")
    sv.ev(tab, "document.body.dispatchEvent(new KeyboardEvent('keydown', {key:'d', bubbles:true})); true")
    assert sv.sp("state")["activeID"] == tab, "synthetic keydown"


def main():
    sv.setup()
    try:
        sv.launch()
        values = sv.cmd({"do": "settings", "find": "single key"})["values"]
        assert values["keys.singleNavigation"] is False
        first = sv.page("one")
        second = sv.page("two")
        sv.sp("select", id=first)
        sv.cmd({"do": "key", "id": first, "text": "g"})
        assert press("j") == first
        assert press("v") == first and not sv.sp("state")["splits"]
        setting(True)
        sv.ev(first, 'window.pageKeys = []; document.addEventListener("keydown", e => pageKeys.push(e.key)); true')
        for char in "nt":
            assert press(char) == first
        assert sv.ev(first, 'pageKeys.join("")') == "nt", "plain N and T belong to the page"
        assert press("j") == second and press("k") == first
        assert press("↓") == second and press("↑") == first
        press("f")
        assert press("j") == first
        press("f")
        press("x")
        assert press("j") == second
        press("x")
        assert set(sv.sp("state")["selected"]) == {first, second}
        press("x")
        press("k")
        press("x")
        assert not sv.sp("state")["selected"]
        sv.cmd({"do": "key", "id": first, "text": "g"})
        test_controls(first)
        sv.cmd({"do": "key", "id": first, "text": "g"})
        assert press("d", repeat=True) == first
        press("d")
        assert first not in sv.order(sv.sp("state")), "D closes the current tab"
        press("z")
        assert any(t["url"].endswith("/one") for t in sv.sp("state")["tabs"])
        for key in (" ", "/"):
            sv.sp("select", id=second)
            sv.cmd({"do": "key", "id": second, "text": "g"})
            press(key)
            for char in "jkd":
                press(char)
            field = sv.cmd({"do": "caret"})
            assert field.get("text") == "jkd", (key, field)
            press("Escape")
            press("Escape")
        sv.sp("select", id=second)
        sv.cmd({"do": "key", "id": second, "text": "g"})
        press("c")
        assert sv.cmd({"do": "probe"})["sheet"]
        press("c", sheet=True)
        assert not sv.cmd({"do": "probe"})["sheet"]
        sv.cmd({"do": "key", "id": second, "text": "g"})
        assert press("v", repeat=True) == second and not sv.sp("state")["splits"], "holding V must not create a split"
        press("v")
        panes = sv.sp("state")["splits"]
        assert len(panes) == 1 and panes[0]["tabs"][0] == second, "V opens a pane beside the current page"
        sv.sp("focus", id=second)
        sv.cmd({"do": "key", "id": second, "text": "g"})
        press("v")
        state = sv.sp("state")
        assert not state["splits"] and set(panes[0]["tabs"]) <= set(sv.order(state)), "V separates the panes and keeps both tabs"
        sv.quit()
        sv.launch()
        assert sv.cmd({"do": "settings", "find": "single key"})["values"]["keys.singleNavigation"] is True
        history = sv.page("history")
        sv.cmd({"do": "key", "id": history, "text": "g"})
        test_turning_off_on_a_restored_page(history)
        print("Single-key navigation, focused controls, key reference, and persistence passed")
    finally:
        sv.finish()


if __name__ == "__main__":
    main()
