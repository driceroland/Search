"""Four pages an agent meets every day, served from 127.0.0.1, for measuring
what each of an agent's tools costs on them (Tests/agent_tokens.py): a long
article, a sign-up form, a list of search results and a page drawn by its
own script. Nothing from the network; the same words on every run, so two
runs can be compared."""

import html
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

WORDS = ("the engine keeps each page in a process of its own and hands the agent only what it asks for "
         "while the person goes on working in the tabs they keep open beside it every morning").split()


def sentence(n, k=18):
    return " ".join(WORDS[(n * 7 + i) % len(WORDS)] for i in range(k)).capitalize() + "."


def paragraph(n, k=6):
    return " ".join(sentence(n * 13 + i) for i in range(k))


def nav():
    links = "".join(f'<li><a href="/section/{s.lower()}">{s}</a></li>' for s in
                    ["News", "World", "Business", "Tech", "Science", "Health", "Sport", "Culture", "Travel", "Opinion",
                     "Video", "Podcasts"])
    return f'<header><a href="/">The Daily Probe</a><nav><ul>{links}</ul></nav>' \
           f'<form action="/results" role="search"><input type="search" name="q" aria-label="Search the site">' \
           f'<button>Search</button></form><button>Sign in</button></header>'


def footer():
    links = "".join(f'<a href="/about/{i}">Footer link {i}</a> ' for i in range(20))
    return f"<footer><p>{links}</p><p>© 2026 The Daily Probe</p></footer>"


def article():
    parts = []
    for s in range(5):
        parts.append(f"<h2>Part {s + 1}: what the engine keeps</h2>")
        parts += [f"<p>{paragraph(s * 5 + p)}</p>" for p in range(5)]
    related = "".join(f'<li><a href="/story/{i}">Related story number {i} about engines</a></li>' for i in range(15))
    comments = "".join(
        f'<li class="comment"><b>Reader {i}</b><p>{sentence(i * 3)}</p><button>Reply</button><button>Like</button></li>'
        for i in range(10))
    return (f"<!doctype html><title>How a browser keeps pages apart</title>{nav()}"
            f"<main><article><h1>How a browser keeps pages apart</h1><p class=byline>By A. Writer · 12 min read</p>"
            f"{''.join(parts)}</article>"
            f"<section aria-label=Comments><h2>Comments</h2><ul>{comments}</ul></section></main>"
            f"<aside><h2>Related</h2><ul>{related}</ul></aside>{footer()}")


COUNTRIES = ["France", "Germany", "Spain", "Italy", "Portugal", "Belgium", "Netherlands", "Switzerland", "Austria",
             "Ireland", "United Kingdom", "Canada", "United States", "Mexico", "Brazil", "Argentina", "Japan",
             "Korea", "India", "Australia", "New Zealand", "Norway", "Sweden", "Finland", "Denmark", "Poland",
             "Greece", "Turkey", "Egypt", "Morocco"]


def form():
    options = "".join(f"<option>{c}</option>" for c in COUNTRIES)
    plans = "".join(f'<label><input type=radio name=plan value="{p}"> {p}</label>' for p in ("Free", "Pro", "Team"))
    return (f"<!doctype html><title>Create your account</title>{nav()}<main><h1>Create your account</h1>"
            f"<form action=/welcome method=get>"
            f"<label>First name <input name=first required></label>"
            f"<label>Last name <input name=last required></label>"
            f"<label>Email <input type=email name=email required></label>"
            f"<label>Password <input type=password name=pw required></label>"
            f"<label>Country <select name=country>{options}</select></label>"
            f"<fieldset><legend>Plan</legend>{plans}</fieldset>"
            f"<label><input type=checkbox name=news> Send me the newsletter</label>"
            f"<label><input type=checkbox name=terms required> I accept the terms</label>"
            f"<label>Anything else? <textarea name=note></textarea></label>"
            f"<button>Create account</button></form>"
            f"<p>{paragraph(3, 3)}</p></main>{footer()}")


TITLES = [f"Result {i}: notes on page processes and engines" for i in range(20)]
TITLES[13] = "WebKit content worlds explained"


def results(q):
    filters = "".join(f"<button aria-pressed=false>{f}</button>" for f in
                      ("All", "Images", "Videos", "News", "Maps", "Shopping", "Books", "Past year"))
    items = "".join(
        f'<li class=result><h3><a href="/doc/{i}">{t}</a></h3><cite>https://example.org/doc/{i}</cite>'
        f'<p>{sentence(i, 30)}</p><a href="/cache/{i}">Cached</a> <a href="/similar/{i}">Similar</a></li>'
        for i, t in enumerate(TITLES))
    pages = "".join(f'<a href="/results?q={html.escape(q)}&p={p}">{p}</a> ' for p in range(1, 11))
    return (f"<!doctype html><title>{html.escape(q)} - Probe Search</title>{nav()}<main>"
            f"<div role=toolbar aria-label=Filters>{filters}</div><p>About 1,240 results</p>"
            f"<ol>{items}</ol><nav aria-label=Pages>{pages}<a href=/results?p=2>Next</a></nav></main>{footer()}")


def doc(i):
    return (f"<!doctype html><title>{TITLES[i] if i < len(TITLES) else 'doc'}</title><main><h1>"
            f"{TITLES[i] if i < len(TITLES) else 'doc'}</h1><p>{paragraph(i, 4)}</p></main>")


APP = """<!doctype html><title>Tasks</title><style>.hide{display:none}</style>
<div id=root><p>Loading…</p></div>
<script>
var tasks = [];
for (var i = 0; i < 15; i++) tasks.push({ t: 'Task number ' + (i + 1) + ' for the week', done: i % 3 === 0 });
var tab = 'All';
function draw() {
  var root = document.getElementById('root');
  root.innerHTML = '';
  var h = document.createElement('h1'); h.textContent = 'My tasks'; root.appendChild(h);
  var bar = document.createElement('div'); bar.setAttribute('role', 'tablist');
  ['All', 'Open', 'Done', 'Archive'].forEach(function (name) {
    var b = document.createElement('button'); b.setAttribute('role', 'tab'); b.textContent = name;
    b.setAttribute('aria-selected', String(name === tab));
    b.onclick = function () { tab = name; draw(); };
    bar.appendChild(b);
  });
  root.appendChild(bar);
  var add = document.createElement('div');
  add.innerHTML = '<input id=new aria-label="New task" placeholder="What needs doing?"> <button id=add>Add task</button>';
  root.appendChild(add);
  add.querySelector('#add').onclick = function () {
    var v = add.querySelector('#new').value.trim();
    if (v) { tasks.push({ t: v, done: false }); draw(); }
  };
  var ul = document.createElement('ul');
  tasks.forEach(function (task, n) {
    if (tab === 'Open' && task.done || tab === 'Done' && !task.done || tab === 'Archive') return;
    var li = document.createElement('li');
    var c = document.createElement('input'); c.type = 'checkbox'; c.checked = task.done; c.setAttribute('aria-label', task.t);
    c.onchange = function () { task.done = c.checked; };
    var s = document.createElement('span'); s.textContent = ' ' + task.t + ' ';
    var d = document.createElement('button'); d.textContent = 'Delete'; d.onclick = function () { tasks.splice(n, 1); draw(); };
    li.appendChild(c); li.appendChild(s); li.appendChild(d); ul.appendChild(li);
  });
  root.appendChild(ul);
  var p = document.createElement('p'); p.textContent = tasks.length + ' tasks'; root.appendChild(p);
}
setTimeout(draw, 600);
</script>"""


# ---- the three tasks of a user's comparison with another browser's CLI
# (Tests/agent_tasks.py): read a delivery time off a product page, follow
# a link and read a code on the page it goes to, fill four fields and check
# the receipt they make. Each page carries what a real one around it does
# (a header, a footer, related things), so a read that takes everything
# pays for it.

def product():
    related = "".join(f'<li><a href="/product/{i}">Related lamp {i}</a> <span>€{19 + i}.00</span></li>' for i in range(12))
    reviews = "".join(f'<li><b>Buyer {i}</b> ★★★★☆<p>{sentence(i * 5, 24)}</p></li>' for i in range(8))
    specs = "".join(f"<tr><th>Spec {i}</th><td>{sentence(i, 6)}</td></tr>" for i in range(10))
    return (f"<!doctype html><title>Desk lamp, brass</title>{nav()}<main><h1>Desk lamp, brass</h1>"
            f"<p class=price>€89.00</p><p>{paragraph(2, 3)}</p>"
            f"<section aria-label=Delivery><h2>Delivery</h2><p id=delivery>Order within 3 h 12 min: "
            f"<strong>delivered Tuesday 3 December, 08:00–12:00</strong></p><p>Free returns for 30 days.</p></section>"
            f"<button>Add to basket</button><table>{specs}</table>"
            f"<section aria-label=Reviews><h2>Reviews</h2><ul>{reviews}</ul></section>"
            f"<aside><h2>You may also like</h2><ul>{related}</ul></aside></main>{footer()}")


def start():
    links = "".join(f'<li><a href="/help/{i}">Help topic {i}</a></li>' for i in range(15))
    return (f"<!doctype html><title>Your order</title>{nav()}<main><h1>Your order</h1><p>{paragraph(4, 2)}</p>"
            f"<p><a href=/code id=next>Show my pickup code</a></p><ul>{links}</ul></main>{footer()}")


def code():
    return (f"<!doctype html><title>Pickup code</title>{nav()}<main><h1>Pickup code</h1><p>{paragraph(5, 2)}</p>"
            f"<p>Your pickup code is <code id=code>K7-4Q2X</code>. Show it at the desk.</p>"
            f"<p>{paragraph(6, 3)}</p></main>{footer()}")


def checkout():
    return (f"<!doctype html><title>Checkout</title>{nav()}<main><h1>Checkout</h1>"
            f"<form action=/receipt method=get id=checkout>"
            f"<label>Full name <input name=name id=name required></label>"
            f"<label>Email <input type=email name=email id=email required></label>"
            f"<label>Street address <input name=street id=street required></label>"
            f"<label>City <input name=city id=city required></label>"
            f"<button id=place>Place order</button></form><p>{paragraph(7, 3)}</p></main>{footer()}")


def receipt(q):
    def v(k):
        return html.escape(q.get(k, [""])[0])
    return (f"<!doctype html><title>Receipt</title>{nav()}<main><h1>Receipt</h1>"
            f"<p id=receipt>Order R-20481 for {v('name')} ({v('email')}), shipping to {v('street')}, {v('city')}.</p>"
            f"<p>{paragraph(8, 2)}</p></main>{footer()}")


def manual():
    parts = []
    for s in range(180):
        body = f"<p>{paragraph(s, 2)}</p>"
        if s == 137:
            body = "<p>To reset the controller, hold the reset button for <b>12 seconds</b> until the light blinks amber.</p>" + body
        parts.append(f'<section id=s{s}><h2>{s + 1}. Chapter {s + 1}: setting {s + 1}</h2>{body}</section>')
    return (f"<!doctype html><title>Controller manual</title>{nav()}<main><h1>Controller manual</h1>"
            f"{''.join(parts)}</main>{footer()}")


class Pages(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        q = parse_qs(url.query)
        if url.path == "/article":
            body = article()
        elif url.path == "/form":
            body = form()
        elif url.path == "/welcome":
            body = f"<!doctype html><title>Welcome</title><h1>Welcome {html.escape(q.get('first', [''])[0])}</h1>" \
                   f"<p>Your {html.escape(q.get('plan', ['?'])[0])} account is ready.</p>"
        elif url.path == "/results":
            body = results(q.get("q", ["webkit"])[0])
        elif url.path.startswith("/doc/"):
            body = doc(int(url.path.rsplit("/", 1)[1] or 0))
        elif url.path == "/app":
            body = APP
        elif url.path == "/product":
            body = product()
        elif url.path == "/start":
            body = start()
        elif url.path == "/code":
            body = code()
        elif url.path == "/checkout":
            body = checkout()
        elif url.path == "/receipt":
            body = receipt(q)
        elif url.path == "/manual":
            body = manual()
        else:
            body = f"<!doctype html><title>{html.escape(url.path)}</title><p>{html.escape(url.path)}</p>"
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


def serve():
    srv = ThreadingHTTPServer(("127.0.0.1", 0), Pages)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return f"http://127.0.0.1:{srv.server_port}"
