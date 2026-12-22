# Setting up PokePop

This guide is for the coding agent that a person has asked to install PokePop. Follow it from top to bottom. It tells you what to check, what to ask, what to run and what to say. A person can read it too.

## How it should feel

The person should only have to say yes once and, if they use Codex, click once at the end. Agents in the cloud, such as Muse or Grok Bot, add one paste each. You do everything else yourself: checking, installing, showing it working, and checking that it works.

- Reply in their language. Keep messages short.
- Ask exactly one question before installing (step 2). Checking things needs no permission.
- Never click Allow or Deny on the pet for them, never answer an approval on their behalf, and never edit their agents' settings by hand. The installer does that.
- Never trust hooks on their behalf in an agent that asks for it (Codex does). It is the one click that has to be theirs: it lets PokePop see and answer the agent's requests.

## 1. Check, without asking

```sh
uname -s && sw_vers -productVersion   # Darwin, 14 or later
claude --version                      # Claude Code
command -v codex || ls /Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex   # Codex
ls -d /Applications/Cursor.app        # Cursor (Finder may show it as "Grok Build")
```

Also look for assistants that run in the cloud, by their Mac apps:

```sh
ls -d /Applications/Muse.app "/Applications/Grok Bot.app" /Applications/ChatGPT.app /Applications/Claude.app /Applications/Perplexity.app 2>/dev/null
```

If this is not a Mac with macOS 14 or later, stop and say PokePop needs it. It is fine if none of the three coding agents is there: the cloud assistants below work without them.

| Agent | What the companion does | What installing changes |
|---|---|---|
| Claude Code (terminal and the Claude desktop app) | Shows every session; requests can be answered on the pet. | Adds a Claude Code plugin through the `claude` command. A desktop-app user without the command needs Anthropic's install instructions first. |
| Codex (terminal and the ChatGPT app) | Shows every session; requests can be answered on the pet. | Adds a Codex plugin through the `codex` command (the ChatGPT app carries one). Codex runs it after the person trusts its hooks once. |
| Cursor (Finder may call it "Grok Build") | Shows every chat. Every command and MCP tool waits for a click on the pet first; when the pet is not running or is hidden, Cursor carries on as usual. | Adds lines to `~/.cursor/hooks.json`, keeping theirs and backing the file up first. |

Assistants that run in the cloud cannot reach this Mac, so they report through PokePop's relay instead (`pokepop connect <agent>`, after installing). The companion shows what they are doing; it cannot answer their requests, and they earn no experience.

| Agent | How it connects |
|---|---|
| Muse, Grok Bot, Manus, any agent that can call a web address | The person sends it one message with the link; it connects itself. Muse asks before each request; they should choose "Always allow this site". |
| ChatGPT, Claude (web and apps), Perplexity | The person adds the link as a custom connector in its settings, then sends it the message. |
| Gemini CLI | Add the link to `~/.gemini/settings.json`, then send the message. |

Reports pass through the PokePop relay (liang-song.com/pokepop) and are deleted as soon as the Mac collects them. Say so when they pick a cloud agent. Someone who would rather not can run their own relay: see [relay/README.md](relay/README.md).

## 2. Ask once

One message, one question: which agents to connect. List the ones you found, coding agents first, and say what each gets. Something like:

> PokePop puts a small pixel Pokémon on your desktop that shows what your agents are doing. I found Claude Code and Codex (you can approve their requests on the pet), and Muse and Grok Bot (the pet shows what they are doing; their reports pass through PokePop's relay and are deleted once your Mac has them). I'll connect all four, download it (about 15 MB) and start it at login. It can be removed with one command. Go ahead, or should I leave any out?

If they want fewer coding agents or no start at login, use the flags below. Connect the cloud agents they chose in step 4.

## 3. Install

```sh
curl -fsSL https://github.com/LiangSTL/PokePop/raw/main/install.sh | sh
# only some agents, or not at login:  ... | sh -s -- --claude --codex --cursor --no-login
```

From a copy of this repository, `./install.sh` with the same flags builds it there instead; that needs Apple's command line tools. If the installer stops, read its message and fix what it names; do not change the code.

## 4. Connect the cloud agents they chose

For each one, run (names: muse, grokbot, chatgpt, claude, gemini, manus, perplexity, other):

```sh
~/.pokepop/bin/pokepop connect muse --json
```

It prints the agent's link, a `message` to send it and, for some agents, `steps` to do first. The link is the same mailbox for every agent on this Mac. Give the person, for each agent, the steps (if any) and then the message in a code block, ready to copy. Tell them it is one paste and that the agent shows up on the companion as soon as it answers. Do not paste it into their agents yourself, and do not approve the agent's requests for them.

When they say it is done, run `pokepop status`: the agent should be listed, usually as Finished with "Connected to PokePop". If it is not there after a minute, ask what the agent replied; most often it needs the step again.

## 5. Show it working

Tell them to look at the bottom-right of the screen, then play the demo. It needs nobody at the screen:

```sh
sh ~/.pokepop/marketplace-pokepop/demo.sh --no-card
```

While it runs (about half a minute), say in one or two sentences what they are seeing: it reads, edits and runs commands while an agent works, gets upset when something fails and celebrates when work is done. When an agent needs them, a card shows the whole request and waits for their click; they can still answer in the agent as usual.

## 6. Finish, with the one click

Every companion starts as an egg, hatches on the first day and evolves as their agents finish real work. In your last message, say briefly:

- Only sessions started from now on show up.
- Click the companion to see its level and sessions, drag it anywhere, right-click to change Pokémon, sleep or hide it. The Poké Ball in the menu bar brings it back.
- Cloud agents show what they are doing; approvals still happen in their own apps. `pokepop disconnect cloud` disconnects all of them and deletes their mailbox on the relay.
- If they would like a different Pokémon, they can just tell you (follow [the choose-companion skill](plugin/skills/choose-companion/SKILL.md)).

If they connected Codex, end with the one thing left for them, on its own line:

> Last step: in the ChatGPT settings window that just opened, search "Hooks" and trust PokePop. Tell me when it's done.

The installer opens that window itself when the ChatGPT app is installed (run `open codex://settings` to open it again). For the Codex terminal only, the step is: type `/hooks` and trust PokePop.

When they say it is done, check it yourself: start a short Codex task, for example `codex exec --skip-git-repo-check "Reply with ok"` in an empty folder, and run `pokepop status` while it runs. The session should be listed. If it is not, ask them to look at `/hooks` again.

Later: to update or connect another agent, run the install line again (Codex keeps its trust unless PokePop's hooks change). To remove it: `sh ~/.pokepop/uninstall.sh` (add `--all` to also delete the companion's progress).

## If something is wrong

| What they see | What to check |
|---|---|
| No companion on screen | `pokepop status`. If it says PokePop is not running, start it with `pokepop`. If it runs but cannot be seen, it may be on another display. |
| It never reacts | The session was started before installing: start a new one. Then check the agent: `claude plugin list` should show `pokepop@pokepop` enabled; in Codex, `/hooks` should show the PokePop hooks as trusted; for Cursor, `~/.cursor/hooks.json` should list PokePop's `send.sh`. |
| It is not on screen, and `pokepop status` says it is hidden | Click the Poké Ball in the menu bar and choose Show, or run `pokepop wake`. |
| `pokepop: command not found` | Use `~/.pokepop/bin/pokepop`, or add `~/.local/bin` to their PATH. |
| A cloud agent never shows up | `pokepop status` must list it after its first report. Ask the agent to call report_status again; ask what it replied. "This PokePop link no longer works" means the mailbox was deleted: run `pokepop connect <agent>` again and send the new message. Reports only show while PokePop is running; ones sent while it was off arrive when it starts, within 24 hours. |
| No approval card, although the agent asks | The agent asks in its own window too, and either answer works. The card appears only while the companion is running and awake. |
| It shows a session that has ended | Sessions that end without saying so are cleared after a while. Restarting the companion clears them now. |

If none of this helps, collect the output of `pokepop status`, the version of each connected agent and `sw_vers -productVersion`, and help them open an issue on GitHub. Leave out anything private.
