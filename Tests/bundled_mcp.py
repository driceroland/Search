"""After ./build.sh, exercise the installed stdio helper in a hidden test world."""
import json
import time

from agent_control import BASE, Client, agents, code, node, said, sv, until


def main():
    sv.use("bundled-mcp")
    clients = []
    try:
        sv.setup(agents=True)
        sv.launch()
        a = Client("codex-mcp-client", bundled=True)
        clients.append(a)
        names = {tool["name"] for tool in a.rpc("tools/list")["tools"]}
        assert "open_tab" in names and "read_page" in names
        assert not agents().get("sessions")
        assert a.rpc("tools/call", {"name": "open_tab", "arguments": {}})["isError"]
        assert not agents().get("sessions")

        call = {"name": "open_tab", "arguments": {"url": f"{BASE}/form"}}
        n = a.send("tools/call", call)
        assert until(lambda: agents().get("state") == "asking")
        assert agents()["client"] == "Codex" and not agents()["own"]
        agents("allow")
        opened, err = said("open_tab", {}, a.answer(n))
        assert not err and not agents()["seesTabs"], opened
        page = opened["page"]
        fields, err = a.tool("read_page", page=page)
        assert not err and node(fields, "textbox", "Password")["redacted"]
        assert "hunter2" not in json.dumps(fields)
        typed, err = a.tool("type", element=node(fields, "textbox", "Name")["element"], text="Ada")
        assert not err, typed
        # Use the same stdio client after Search lets go. Only an explicit
        # idle notice can start a new approval on the next tool call.
        agents("idle", after=1, letGo=4)
        assert until(lambda: not agents().get("sessions"), 8)
        agents("idle")
        n = a.send("tools/call", {"name": "list_tabs", "arguments": {}})
        assert until(lambda: agents().get("state") == "asking")
        assert agents()["client"] == "Codex"
        agents("allow")
        listing, err = said("list_tabs", {}, a.answer(n))
        assert not err, listing
        agents("stop")
        assert until(lambda: not agents().get("sessions"))
        assert a.rpc("tools/call", {"name": "list_tabs"})["isError"]

        assert not agents().get("sessions")
        time.sleep(11)  # The ten seconds of quiet after Stop.
        b = Client(bundled=True)
        clients.append(b)
        n = b.send("tools/call", call)
        assert until(lambda: agents().get("state") == "asking")
        agents("deny")
        denied, err = said("open_tab", {}, b.answer(n))
        assert err and code(denied) == "not_allowed", denied
        print("Bundled MCP: discovery, validation, consent, reading, typing, idle reconnect, Stop and denial passed.")
    finally:
        for client in clients:
            client.close()
        sv.finish()


if __name__ == "__main__":
    main()
