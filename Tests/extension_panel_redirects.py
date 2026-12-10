#!/usr/bin/env python3
"""Check embedded XHR redirects and HTTP challenges over loopback.

Build first (`./build.sh debug`), then `python3 Tests/extension_panel_redirects.py`.
"""
from http.server import ThreadingHTTPServer
import json
import sys
import threading

import extension_panel_sign_in as fixture


def credentials(request):
    return (request.headers.get("Authorization") == f"Bearer {fixture.ACCESS}",
            request.headers.get("Cookie") is not None)


class Destination(fixture.Provider):
    def do_POST(self):
        self.server.received.append((self.headers.get("Authorization") is not None,
                                     self.headers.get("Cookie") is not None))
        self.send(200, '{"name":"Fixture Destination"}', Content_Type="application/json")


class Origin(fixture.Provider):
    def do_POST(self):
        if self.path == "/same-origin":
            self.send(307, Location="/same-origin-finished")
        elif self.path == "/same-origin-finished":
            self.server.same.append(credentials(self))
            self.send(200, '{"name":"Fixture Destination"}', Content_Type="application/json")
        elif self.path == "/cross-origin":
            self.send(307, Location=f"http://127.0.0.1:{self.server.destination.server_port}/finished")
        elif self.path == "/challenge":
            self.server.challenges.append(credentials(self))
            self.send(401, "Login required", WWW_Authenticate='Basic realm="fixture"')
        else:
            super().do_POST()


def check(folder, server, site, website):
    server.same = []
    server.challenges = []
    panel = folder / "panel.js"
    source = panel.read_text()
    requests = f"""
  const same = await account({json.dumps(site + "/same-origin")}, reply.access);
  const cross = await account({json.dumps(site + "/cross-origin")}, reply.access);
  const challenge = await account({json.dumps(site + "/challenge")}, reply.access);
  if (same.status !== 200 || cross.status !== 200 || ![0, 401].includes(challenge.status)) {{
    report("redirect-failed", "Redirect test did not complete", "One response did not match.", "error");
    return;
  }}
"""
    before_denial = '  const denied = await account(website + "/account", reply.access);'
    assert source.count(before_denial) == 1
    panel.write_text(source.replace(before_denial, requests + before_denial))

    with ThreadingHTTPServer(("127.0.0.1", 0), Destination) as destination:
        server.destination = destination
        destination.received = []
        threading.Thread(target=destination.serve_forever, daemon=True).start()
        try:
            result = fixture.check(folder, server, site, website)
        finally:
            destination.shutdown()

    # These requests run after both successful panels, including the one
    # reopened after quitting. The transport-disabled panel never reaches them.
    result.ok("a granted same-origin redirect keeps Authorization and omits cookies",
              server.same == [(True, False)] * 2, server.same)
    result.ok("a granted redirect across ports drops Authorization and omits cookies",
              destination.received == [(False, False)] * 2, destination.received)
    result.ok("an HTTP authentication challenge does not replay the POST",
              server.challenges == [(True, False)] * 2, server.challenges)
    return result


if __name__ == "__main__":
    sys.exit(fixture.main(provider=Origin, check_flow=check))
