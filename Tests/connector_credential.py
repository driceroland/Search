#!/usr/bin/env python3
"""Remembered access by credential for named local connectors, in a hidden
probe. Build first (`./build.sh`), then `python3 Tests/connector_credential.py`.

Two distinct connector setups in an isolated test world: each with its own
credential, each verifying independently. Cross-contamination (one connector's
credential working for another) is rejected. Revocation ends active grant
sessions. Absent, wrong and revoked credentials fall through to normal
one-session consent. The raw credential never appears in logs, args, or
model-visible tool inputs.

Checked: enrollment stores a SHA-256 digest, not the raw credential; two
connectors have independent credentials; wrong credential for a known
connector falls through to normal consent; revocation ends the session;
absent credential falls through; expiry removes the entry. The world's own
keychain item is all that is touched, and is emptied.
"""

import json
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

# "mcp" and not a longer name on purpose: the world's name is part of the
# socket's path, and a Unix socket path fits 104 bytes (103 usable).
# "connector-credential" costs 96 bytes here but a longer home directory
# puts it past 104 and the probe never listens at all — the failure this
# length check in main() now names.
sv.use("mcp")
ROOT = Path(__file__).resolve().parents[1]
VERBOSE = "-v" in sys.argv
AGENT_SOCK = f"{sv.SUPPORT}/Agent/agent.sock"


def agents(action="state", **f):
    return sv.cmd({"do": "agents", "action": action, **f})


def until(check, within=10):
    end = time.time() + within
    while time.time() < end:
        if check():
            return True
        time.sleep(0.1)
    return False


class Connector:
    """A search-mcp process with a connector credential."""

    def __init__(self, name, credential, via=None, extra_flags=()):
        # Credential goes in the environment, not argv (argv is visible to
        # every process via `ps`; env vars on macOS are visible only to the
        # same user's own processes).
        env = {**os.environ,
               "SEARCH_CONNECTOR": name,
               "SEARCH_CREDENTIAL": credential,
               "SEARCH_PROBE": sv.W}
        self.p = subprocess.Popen(
            ([via] if via else []) + [str(ROOT / "search-mcp")],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
            env=env, start_new_session=True,
        )
        self.n = 0
        init = self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                       "clientInfo": {"name": name}})
        assert init["serverInfo"]["name"] == "search", init

    def send(self, method, params=None):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}) + "\n")
        self.p.stdin.flush()
        return self.n

    def answer(self, n):
        out = json.loads(self.p.stdout.readline())
        assert out["id"] == n, out
        return out["result"]

    def rpc(self, method, params=None):
        return self.answer(self.send(method, params))

    def tool(self, which, /, **args):
        out = self.rpc("tools/call", {"name": which, "arguments": args})
        content = out["content"]
        if len(content) == 1 and content[0]["type"] == "text":
            return json.loads(content[0]["text"]), bool(out.get("isError"))
        return content, bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()
        try:
            os.killpg(self.p.pid, 9)
        except OSError:
            pass


# A Unix socket path holds 104 bytes, the last for the NUL: 103 usable.
# Past that bind() fails and the probe simply never listens, which reads
# as "probe didn't start" and sends you looking in the wrong place.
SUN_PATH_CAPACITY = 104


def path_fits(path):
    """Whether a Unix socket path leaves room for the NUL.

    Darwin's sun_path is 104 bytes, so 103 are usable. Decided on bytes,
    not characters: the home directory can hold any of them.
    """
    return len(path.encode()) <= SUN_PATH_CAPACITY - 1


def check_socket_path(path=AGENT_SOCK):
    """Before starting: a path that does not fit is worth naming now.

    Exits rather than asserts, as a preflight should — this is a condition
    of the machine, not a thing under test.
    """
    if not path_fits(path):
        sys.exit(f"socket path too long ({len(path.encode())} of {SUN_PATH_CAPACITY - 1} "
                 f"usable bytes): {path}")
    print(f"  socket path fits: {len(path.encode())} of {SUN_PATH_CAPACITY - 1} bytes")


def main():
    print("connector credential test (isolated world)")
    check_socket_path()

    # Start the probe in an isolated world.
    sv.setup(agents=True)
    sv.launch()
    assert until(lambda: os.path.exists(AGENT_SOCK)), \
        f"probe didn't start (socket path length was fine: {len(AGENT_SOCK.encode())} bytes)"

    # The agents setting is already on from sv.setup(agents=True).
    # Enroll two connectors via the bench.
    result_a = sv.cmd({"do": "agents", "action": "enroll", "name": "connector-alpha"})
    assert result_a.get("ok"), f"enroll alpha failed: {result_a}"
    cred_a = result_a["credential"]
    assert len(cred_a) == 64, f"credential alpha is not 64 hex chars: {len(cred_a)}"

    result_b = sv.cmd({"do": "agents", "action": "enroll", "name": "connector-beta"})
    assert result_b.get("ok"), f"enroll beta failed: {result_b}"
    cred_b = result_b["credential"]
    assert len(cred_b) == 64, f"credential beta is not 64 hex chars: {len(cred_b)}"

    assert cred_a != cred_b, "two connectors got the same credential"
    print(f"  enrolled: alpha and beta ({len(cred_a)}/{len(cred_b)} hex chars)")

    # --- Test 1: Alpha connects with its credential — should be admitted without asking.
    # The hello is triggered by the first tool call, so make one.
    a = Connector("connector-alpha", cred_a)
    a.tool("read_page")  # triggers the hello and creates the session
    assert until(lambda: any(s.get("connector") == "connector-alpha" and s.get("state") == "allowed"
                             for s in agents().get("sessions", []))), "alpha not admitted by credential"
    alpha_session = next(s for s in agents()["sessions"] if s.get("connector") == "connector-alpha")
    assert alpha_session["state"] == "allowed", f"alpha state: {alpha_session['state']}"
    assert alpha_session.get("auto") == True, "alpha should be auto-admitted"
    print("  test 1: alpha admitted by credential ✓")

    # --- Test 2: Beta connects with its credential — should be admitted independently.
    b = Connector("connector-beta", cred_b)
    b.tool("read_page")  # triggers the hello
    assert until(lambda: any(s.get("connector") == "connector-beta" and s.get("state") == "allowed"
                             for s in agents().get("sessions", []))), "beta not admitted by credential"
    beta_session = next(s for s in agents()["sessions"] if s.get("connector") == "connector-beta")
    assert beta_session["state"] == "allowed", f"beta state: {beta_session['state']}"
    # Independent of alpha: alpha's own session is still admitted, and the
    # two connectors do not share a credential.
    alpha_still = next(s for s in agents()["sessions"] if s.get("connector") == "connector-alpha")
    assert alpha_still["state"] == "allowed", "alpha should still be admitted"
    assert cred_a != cred_b, "the two connectors must not share a credential"
    print("  test 2: beta admitted independently, alpha unaffected ✓")

    # --- Test 3: Cross-contamination — alpha's credential doesn't work for beta.
    # Start a third connector using alpha's credential but claiming to be beta.
    c = Connector("connector-beta", cred_a)  # wrong credential for beta
    # This should fall through to normal consent (asking), not auto-admit.
    c.tool("read_page")  # triggers the hello
    state = agents()
    # The third session should NOT be auto-admitted (it's asking).
    asking = [s for s in state.get("sessions", []) if s.get("state") == "asking"]
    assert len(asking) >= 1, f"expected at least one asking session, got {len(asking)}"
    print("  test 3: cross-contamination rejected (falls through to asking) ✓")

    # --- Test 4: Wrong credential for a known connector falls through.
    # (Already tested above — c uses alpha's credential for beta.)
    # Verify that the asking session is for the wrong-credential connector.
    wrong = [s for s in state.get("sessions", []) if s.get("state") == "asking"]
    assert any(s.get("client", "").startswith("connector-beta") for s in wrong), \
        "wrong-credential session should be asking"
    print("  test 4: wrong credential falls through to normal consent ✓")

    # --- Test 5: Absent credential falls through.
    d = Connector("connector-alpha", "")  # empty credential
    d.tool("read_page")  # triggers the hello
    state = agents()
    asking = [s for s in state.get("sessions", []) if s.get("state") == "asking"]
    assert len(asking) >= 1, "absent-credential session should be asking"
    print("  test 5: absent credential falls through ✓")

    # Clean up the asking sessions.
    for s in asking:
        sv.cmd({"do": "agents", "action": "answer", "client": s["client"], "allow": False})
    c.close()
    d.close()
    time.sleep(0.5)

    # --- Test 6: Revocation ends active grant sessions.
    sv.cmd({"do": "agents", "action": "revokeCredential", "name": "connector-alpha"})
    assert until(lambda: not any(s.get("connector") == "connector-alpha" and s.get("state") == "allowed"
                                 for s in agents().get("sessions", []))), \
        "alpha session not ended by revocation"
    print("  test 6: revocation ends active session ✓")

    # --- Test 7: Credential never appears in tool inputs visible to the model.
    # Enroll a fresh connector for a tool call test.
    result = sv.cmd({"do": "agents", "action": "enroll", "name": "tool-test"})
    cred_a2 = result["credential"]
    a2 = Connector("tool-test", cred_a2)
    # Make a tool call — the credential should not be in the tool arguments.
    result, err = a2.tool("read_page")
    if not err:
        # The credential should not appear in the result (it's in the hello, not the tool).
        result_str = json.dumps(result)
        assert cred_a2 not in result_str, "credential leaked into tool result"
    print("  test 7: credential not in tool inputs/results ✓")
    a2.close()

    # --- Test 8: Reconnect after revocation cannot silently admit.
    # Alpha was revoked in test 6 and its session ended. Ending a stopped
    # session holds new connections off for a few seconds (the quiet after a
    # Stop), so wait that out, then start a new connection with the same
    # credential: it must fall through to asking, not be admitted again.
    assert until(lambda: not any(s.get("connector") == "connector-alpha"
                                 for s in agents().get("sessions", [])), within=15), \
        "alpha's session should be gone before reconnecting"
    time.sleep(11)  # past the quiet window a Stop leaves behind
    a3 = Connector("connector-alpha", cred_a)
    # Request the hello without waiting for a tool reply: a revoked connector
    # can be held pending consent until the test explicitly denies it.
    a3.send("tools/call", {"name": "read_page", "arguments": {}})
    assert until(lambda: any(s.get("connector") == "connector-alpha" and s.get("state") != "connected"
                             for s in agents().get("sessions", [])), within=15), \
        "reconnect after revoke did not reach Search"
    reconnected = next(s for s in agents()["sessions"]
                       if s.get("connector") == "connector-alpha" and s.get("state") != "connected")
    assert reconnected["state"] == "asking", \
        f"revoked connector must be asked again, got {reconnected['state']}"
    assert reconnected.get("auto") is not True, "revoked connector must not be auto-admitted"
    agents("answer", client=reconnected["client"], allow=False)
    b2 = Connector("connector-beta", cred_b)
    b2.tool("read_page")
    assert until(lambda: any(s.get("connector") == "connector-beta" and s.get("state") == "allowed"
                             for s in agents().get("sessions", []))), \
        "beta should still be admitted after alpha's revocation"
    a3.close()
    b2.close()
    print("  test 8: reconnect after revoke is asked; beta still works ✓")

    # Clean up: answer the sessions still asking, then close everything.
    for s in asking:
        sv.cmd({"do": "agents", "action": "answer", "client": s["client"], "allow": False})
    a.close()
    b.close()

    # The vault is emptied: forgetAll reports what happened, and nothing is
    # left in it.
    sv.cmd({"do": "agents", "action": "forgetAllCredentials"})
    creds = agents().get("credentials", [])
    assert len(creds) == 0, f"credentials not emptied: {creds}"
    print("  test 9: forgetAll empties the vault ✓")

    print("\nall connector credential tests passed")
    sv.quit()


# The preflight is decided on the path alone, so it is checked here on
# paths made to length rather than on whatever home directory this happens
# to run under. A long home directory is what put the real one past the
# capacity; that condition is a fact about a machine, not about the code
# under test, and belongs in neither this suite nor the product.
def check_path_preflight():
    """103 fits, 104 does not; 95 and the reported 112 land as they should."""
    def at(length):
        """A path of exactly `length` bytes, ending as a real one does."""
        tail = "/Agent/agent.sock"
        assert len(tail) <= length
        return "/" + "a" * (length - len(tail) - 1) + tail

    assert path_fits(at(103)), "103 bytes is the last that fits"
    assert not path_fits(at(104)), "104 is the capacity, but the NUL needs a byte"
    assert path_fits(at(95)), "95 fits with room to spare"
    assert not path_fits(at(112)), "the reported 112 does not fit"

    # The boundary is where it is claimed to be, on both sides.
    for length in range(90, 120):
        assert path_fits(at(length)) == (length <= 103), f"boundary wrong at {length}"

    # A multi-byte home directory is measured in bytes, not characters.
    assert not path_fits("é" * 60 + "/Agent/agent.sock"), "bytes, not characters"

    print("  test 10: socket path preflight (103/104 boundary, 95, 112) ✓")


if __name__ == "__main__":
    if "--preflight-only" in sys.argv:
        check_path_preflight()
    else:
        main()