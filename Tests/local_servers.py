#!/usr/bin/env python3
"""An https page and a server on this Mac (LocalServers.swift), in the real app.

After ./build.sh, run python3 -B Tests/local_servers.py. Opens
https://example.com in a hidden, disposable world and has the page ask a
plain http server here, as LangGraph Studio asks `langgraph dev`: blocked
until the site is let through, then working, and held to CORS throughout.
Needs the internet for that one page.
"""
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import split_view as sv

SITE = "https://example.com/"
seen = []
failed = []


class Server(BaseHTTPRequestHandler):
    def answer(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        seen.append((self.command, self.path, dict(self.headers)))
        if self.path == "/away":
            self.send_response(302)
            self.send_header("Location", "https://example.com/")
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            return
        self.send_response(200)
        if not self.path.startswith("/closed"):
            self.send_header("Access-Control-Allow-Origin", "*")
            self.send_header("Access-Control-Allow-Methods", "*")
            self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Content-Type", "text/event-stream" if self.path == "/stream" else "application/json")
        self.end_headers()
        if self.command == "OPTIONS":
            return
        if self.path == "/stream":
            for n in range(3):
                self.wfile.write(b"data: %d\n\n" % n)
                self.wfile.flush()
                time.sleep(0.4)
            return
        self.wfile.write(body or b'{"ok":true}')

    do_GET = do_POST = do_DELETE = do_OPTIONS = answer

    def log_message(self, *_):
        pass


def check(name, good, detail=""):
    print("ok  " if good else "FAIL", name, "" if good else detail)
    if not good:
        failed.append(name)


def js(tab, body):
    """Run an async function's body in the page, → what it returned or 'ERR …'."""
    sv.cmd({"do": "eval", "id": tab, "js": "window.__r=undefined;(async()=>{%s})().then(v=>window.__r=JSON.stringify(v),e=>window.__r=JSON.stringify('ERR '+e.message));1" % body})
    for _ in range(60):
        out = sv.cmd({"do": "eval", "id": tab, "js": "window.__r"})
        value = out.get("result", out.get("value"))
        if isinstance(value, str) and value:
            return json.loads(value)
        time.sleep(0.1)
    return "no answer: %s" % out


def loaded(tab):
    for _ in range(100):
        out = sv.cmd({"do": "eval", "id": tab, "js": "document.readyState + ' ' + location.href"})
        if str(out.get("result", out.get("value"))) == "complete " + SITE:
            return
        time.sleep(0.1)
    raise SystemExit("the page never loaded: %s" % out)


def run(port):
    base = f"http://127.0.0.1:{port}"
    tab = sv.cmd({"do": "open", "url": SITE})["id"]
    loaded(tab)
    get = f"return await (await fetch('{base}/info')).text()"

    check("off: blocked", str(js(tab, get)).startswith("ERR"))
    sv.cmd({"do": "devmode", "id": tab, "set": True})
    check("Developer Mode alone: still blocked", str(js(tab, get)).startswith("ERR"))
    check("… and nothing reached the server", not seen, seen)

    state = sv.cmd({"do": "devmode", "id": tab, "reach": True})
    check("let through", state.get("reach") is True, state)
    time.sleep(1)
    loaded(tab)

    out = js(tab, get)
    check("GET", out == '{"ok":true}', out)
    out = js(tab, f"return await (await fetch('http://localhost:{port}/info')).text()")
    check("GET by localhost", out == '{"ok":true}', out)
    out = js(tab, f"const r = await fetch('{base}/info'); return r.url")
    check("the answer keeps its own address", out == base + "/info", out)

    seen.clear()
    out = [js(tab, get) for _ in range(3)]
    check("asked again each time, never from a cache", len(seen) == 3, (out, seen))

    seen.clear()
    post = "{method:'POST',headers:{'Content-Type':'application/json','x-auth-scheme':'langsmith'},body:JSON.stringify({a:1})}"
    out = js(tab, f"return await (await fetch('{base}/runs', {post})).text()")
    check("JSON POST", out == '{"a":1}', out)
    check("… asked first", [s[0] for s in seen] == ["OPTIONS", "POST"], seen)
    out = js(tab, f"return await (await fetch(new Request('{base}/runs', {post}))).text()")
    check("a Request with a body", out == '{"a":1}', out)
    out = js(tab, f"return (await fetch('{base}/runs/1', {{method:'DELETE'}})).status")
    check("DELETE", out == 200, out)

    out = js(tab, f"const r=(await fetch('{base}/stream')).body.getReader(), t=[], s=performance.now(); for(;;){{const {{done}}=await r.read(); if(done) break; t.push(performance.now()-s)}} return t")
    check("a stream arrives as it is sent", isinstance(out, list) and len(out) == 3 and out[2] - out[0] > 500, out)
    out = js(tab, f"return await new Promise((y,n)=>{{const e=new EventSource('{base}/stream'), g=[]; e.onmessage=m=>{{g.push(m.data); if(g.length==3){{e.close(); y(g)}}}}; e.onerror=()=>{{e.close(); n(new Error('closed'))}}}})")
    check("EventSource", out == ["0", "1", "2"], out)
    out = js(tab, f"return await new Promise((y,n)=>{{const x=new XMLHttpRequest(); x.open('GET','{base}/info'); x.onload=()=>y(x.responseText); x.onerror=()=>n(new Error('xhr')); x.send()}})")
    check("XMLHttpRequest", out == '{"ok":true}', out)

    # WebKit kept answers only once the page had been up a little while.
    time.sleep(3)
    seen.clear()
    xhr = f"return await new Promise(y=>{{const x=new XMLHttpRequest(); x.open('GET','{base}/info'); x.onload=()=>y(x.status); x.onerror=()=>y(0); x.send()}})"
    out = [js(tab, get), js(tab, get), js(tab, xhr), js(tab, xhr)]
    check("… a while after loading too", len(seen) == 4, (out, seen))

    out = js(tab, f"return (await fetch('{base}/closed')).status")
    check("a server that doesn't allow the site stays unread", str(out).startswith("ERR"), out)
    seen.clear()
    out = js(tab, f"return (await fetch('{base}/closed', {post})).status")
    check("… and is sent no JSON POST", str(out).startswith("ERR") and "POST" not in [s[0] for s in seen], (out, seen))
    out = js(tab, f"return (await fetch('{base}/away')).status")
    check("a redirect off this Mac is refused", str(out).startswith("ERR"), out)
    out = js(tab, "return (await fetch('http://neverssl.com/', {mode:'no-cors'})).type")
    check("other http sites stay blocked", str(out).startswith("ERR"), out)
    out = js(tab, "return await (await fetch('https://example.com/')).status")
    check("an ordinary fetch is left alone", out == 200, out)

    # A frame without the site's origin, writing the scheme by hand: a
    # sandboxed one says Origin: null, and is refused before the server.
    seen.clear()
    frame = ("return await new Promise(y=>{const f=document.createElement('iframe'); f.sandbox='allow-scripts';"
             " f.srcdoc=\"<script>fetch('search-local://127.0.0.1:PORT/info').then(r=>r.text())"
             ".then(t=>parent.postMessage('read '+t,'*'),e=>parent.postMessage('ERR '+e.message,'*'))<\\/script>\";"
             " addEventListener('message',m=>y(m.data),{once:true}); document.body.appendChild(f);"
             " setTimeout(()=>y('ERR timeout'),5000)})").replace("PORT", str(port))
    out = js(tab, frame)
    check("a sandboxed frame on the site is refused", str(out).startswith("ERR") and not seen, (out, seen))
    out = js(tab, f"return (await fetch('search-local://127.0.0.1:{port}/info', {{mode:'no-cors'}})).type")
    check("… and so is a request without an Origin", not seen, (out, seen))

    sv.cmd({"do": "devmode", "id": tab, "reach": False})
    seen.clear()
    out = js(tab, get)
    check("off again: refused at once, with no reload", str(out).startswith("ERR") and not seen, (out, seen))


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", 0), Server)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    import os
    sv.use(f"local-servers-{os.getpid()}")
    sv.setup()
    sv.launch()
    try:
        run(server.server_port)
    finally:
        sv.finish()
    print(f"{len(failed)} failed" if failed else "all passed")
    raise SystemExit(bool(failed))
