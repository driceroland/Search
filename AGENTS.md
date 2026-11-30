# Agents

This repo is **savannah**: the Search browser with the Oasis work on top
(Spoof Mode, the floating new tab overlay, the address bar panel, sidebar
sizing). It lives at https://github.com/imbencetsx/savannah and takes newer
Search builds from https://github.com/driceroland/Search (`upstream`).

Read `CONTRIBUTING.md` before changing code. In short: `swift build` builds
clean, `swift test` passes, and nothing secret goes into a commit.

## Mark who made the change

Every commit an AI agent writes, or helps write, says so with a
`Co-Authored-By:` trailer at the end of the commit message. The human stays
the commit author; the agent is the co-author. Use the line for the tool you
are, with the model you are running on:

| Tool | Trailer |
| --- | --- |
| Claude (Claude Code) | `Co-Authored-By: Claude <model> <noreply@anthropic.com>` |
| Antigravity | `Co-Authored-By: Antigravity <model> <noreply@google.com>` |
| ChatGPT / Codex | `Co-Authored-By: ChatGPT <model> <noreply@openai.com>` |

For example:

```
Spoof Mode button beside reload, always in sight

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

- Leave a blank line between the message body and the trailer.
- When more than one agent worked on a change, add one trailer per agent.
- A commit a person wrote alone carries no trailer.
- Pull request descriptions say the same thing in a last line, such as
  `Made with Claude Code`, `Made with Antigravity` or `Made with ChatGPT`.
