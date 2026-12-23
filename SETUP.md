# Setting up PokéPop

This guide is for the coding agent that a person has asked to install PokéPop. Follow it from top to bottom. It tells you what to check, what to ask, what to run and what to say. A person can read it too.

## How it should feel

The person should only have to answer two open questions, one at a time (which Pokémon, then which agents they use), and, if they use Codex, click once at the end. Agents in the cloud, such as Muse or Grok Bot, add one paste each. You do everything else yourself: checking, installing, showing it working, and checking that it works.

- Reply in their language. Keep messages short.
- Ask one thing at a time, in this order: which Pokémon (step 2), then, once their egg is on the desktop, which agents (step 5). Never offer a list of Pokémon to pick from before they have said what they like. Checking things needs no permission.
- Never click Allow or Deny on the pet for them, never answer an approval on their behalf, and never edit their agents' settings by hand. The installer does that.
- Never trust hooks on their behalf in an agent that asks for it (Codex does). It is the one click that has to be theirs: it lets PokéPop see and answer the agent's requests.

## 1. Check, without asking

```sh
uname -s && sw_vers -productVersion   # Darwin, 14 or later
claude --version                      # Claude Code
command -v codex || ls /Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex   # Codex
ls -d /Applications/Cursor.app        # Cursor (Finder may show it as "Grok Build")
```

Also look for assistants that run in the cloud, by their Mac apps:

```sh
ls -d /Applications/Muse.app "/Applications/Grok Bot.app" /Applications/ChatGPT.app /Applications/Claude.app /Applications/Perplexity.app /Applications/Manus.app 2>/dev/null
```

If this is not a Mac with macOS 14 or later, stop and say PokéPop needs it. It is fine if none of the three coding agents is there: the cloud assistants below work without them.

| Agent | What the companion does | What installing changes |
|---|---|---|
| Claude Code (terminal and the Claude desktop app) | Shows every session; requests can be answered on the pet. | Adds a Claude Code plugin through the `claude` command. A desktop-app user without the command needs Anthropic's install instructions first. |
| Codex (terminal and the ChatGPT app) | Shows every session; requests can be answered on the pet. | Adds a Codex plugin through the `codex` command (the ChatGPT app carries one). Codex runs it after the person trusts its hooks once. |
| Cursor (Finder may call it "Grok Build") | Shows every chat. Every command and MCP tool waits for a click on the pet first; when the pet is not running or is hidden, Cursor carries on as usual. | Adds lines to `~/.cursor/hooks.json`, keeping theirs and backing the file up first. |

Assistants that run in the cloud cannot reach this Mac, so they report through PokéPop's relay instead (`pokepop connect <agent>`, after installing). The companion shows what they are doing; it cannot answer their requests, and they earn no experience.

| Agent | How it connects |
|---|---|
| Muse, Grok Bot, Hermes, OpenClaw, Manus, Poke, Hark, Instinct, Wabi, Lindy, Genspark, Copilot, Turnstone, any agent that can call a web address | The person sends it one message with the link; it connects itself. Muse asks before each request; they should choose "Always allow this site". |
| ChatGPT, Claude (web and apps) | The person installs the link once (ChatGPT: as a plugin, on chatgpt.com; Claude: as a custom connector), puts the standing instructions in the agent's settings so every new chat reports, then sends a short message to check it works. |
| Perplexity | The person adds the link as a custom connector in its settings, then sends it the message. |
| Gemini CLI | Add the link to `~/.gemini/settings.json`, then send the message. |

Reports pass through the PokéPop relay (liang-song.com/pokepop) and are deleted as soon as the Mac collects them. Say so when they pick a cloud agent. Someone who would rather not can run their own relay: see [relay/README.md](relay/README.md).

## 2. Ask which Pokémon

Start with the fun part. One message, one open question, and no list of options to pick from:

> PokéPop puts a small pixel Pokémon on your desktop that keeps an eye on your AI agents. Which Pokémon would you like? Tell me a name, or describe what it should be like, and I'll find a few that fit.

Do not ask about agents yet. If they have no preference, choose one yourself in step 4 and tell them they can change it.

## 3. Install it

While you work out their Pokémon, install PokéPop on its own, with no agent connected yet:

```sh
curl -fsSL https://github.com/LiangSTL/PokePop/raw/main/install.sh | sh -s -- --no-agents
```

It downloads about 15 MB and starts at login; it can be removed with one command. From a copy of this repository, `./install.sh --no-agents` builds it there instead; that needs Apple's command line tools. If the installer stops, read its message and fix what it names; do not change the code. Nothing is on the desktop yet: the egg appears only once a Pokémon is chosen.

## 4. Choose their Pokémon

Follow [the choose-companion skill](plugin/skills/choose-companion/SKILL.md) with what they said. A name needs one search; a description becomes a short list, a picture of it and your recommendation. Then run `pokepop choose <id>` and tell them to look at the bottom-right of the screen: their egg is there. Say in one sentence that it hatches after ten minutes once their agents have done a little work, which is the next step.

## 5. Ask which agents they use, and connect them

Now, in a new message, ask one open question, with no list of agents to pick from:

> Your egg hatches from your agents' work. Which agents do you use for your work? Tell me all of them.

Connect what they name, and nothing they did not name. Match their words to the tables in step 1: one they use but you did not find on this Mac still counts (a cloud agent needs no app). If they name one PokéPop cannot connect, say so in a sentence. Say what each gets only for what they named: coding agents can be approved from the pet; cloud agents only show what they are doing, through PokéPop's relay (deleted once their Mac has the report).

Connect the coding agents they named by running the installer again with their flags; agents not named are left as they are:

```sh
curl -fsSL https://github.com/LiangSTL/PokePop/raw/main/install.sh | sh -s -- --claude --codex --cursor
```

Then connect the cloud agents they named (step 6).

## 6. Connect the cloud agents they named

For each one, run (`pokepop connect` lists the names, for example muse, grokbot, hermes, openclaw, chatgpt, claude, poke; `other` for anything else):

```sh
~/.pokepop/bin/pokepop connect muse --json
```

It prints the agent's link, a `message` to send it and, for some agents, `steps` to do first. For ChatGPT and Claude it also prints `instructions`, which go in the agent's settings. The link is the same mailbox for every agent on this Mac. Give the person, for each agent, the steps (if any) and then the message in a code block, ready to copy. Tell them it is one paste and that the agent shows up on the companion as soon as it answers.

ChatGPT and Claude do not carry a connector or a message into new chats on their own, so a message alone works only in the chat it was sent in. For these two, walk the person through the `steps` one at a time and give the `instructions` as their own code block, saying where they go:

- **ChatGPT:** custom MCP servers are added on chatgpt.com in a browser, under Plugins, then + and Add custom MCP server, then installed as a plugin. It needs a name before Create works. Authentication starts as OAuth: the person clicks that box and switches it to no authentication. Until they do, ChatGPT says it couldn't discover OAuth settings and opens OAuth settings; those stay empty. The plugin stays installed, but ChatGPT chooses plugins per message, so the `instructions` go in Settings, Personalization, Custom instructions; typing @PokéPop in a chat makes it use the plugin there. If Add custom MCP server is missing, their plan or workspace admin does not allow custom servers: say so rather than looking for a way around it.
- **Claude:** the link goes in Customize, Connectors, Add, Add custom connector, with Sign-in method set to No sign-in. Once it is switched on in a chat (+, then Connectors), it stays on in new chats and in the desktop and phone apps. The `instructions` go in Claude's personal preferences in Settings. When Claude first asks to use `report_status`, they choose Allow always.

These menus change often. If what the person sees does not match, ask them what the screen shows and follow it. Do not paste it into their agents yourself, and do not approve the agent's requests for them.

When they say it is done, run `pokepop status`: the agent should be listed, usually as Finished with "Connected to PokéPop". If it is not there after a minute, ask what the agent replied; most often it needs the step again.

## 7. Show it working

Play the demo. It needs nobody at the screen:

```sh
sh ~/.pokepop/marketplace-pokepop/demo.sh --no-card
```

While it runs (about half a minute), say in one or two sentences what they are seeing: it reads, edits and runs commands while an agent works, gets upset when something fails and celebrates when work is done. When an agent needs them, a card shows the whole request and waits for their click; they can still answer in the agent as usual.

## 8. Finish, with the one click

In your last message, say briefly:

- Only sessions started from now on show up.
- Click the companion to see its level and sessions, drag it anywhere, right-click to change Pokémon, sleep or hide it. The Poké Ball in the menu bar brings it back.
- Cloud agents show what they are doing; approvals still happen in their own apps. `pokepop disconnect cloud` disconnects all of them and deletes their mailbox on the relay.
- It evolves as their agents finish real work, and asks before each evolution. If they would like a different Pokémon, they can just tell you, or right-click it and choose Hatch a New Pokémon….

If they connected Codex, end with the one thing left for them, on its own line:

> Last step: in the Terminal window that just opened, Codex asks to review hooks. Press 2 (Trust all and continue), then close the window. Tell me when it's done.

The installer opens that window itself: it runs `codex` in an empty folder, and Codex asks to trust new hooks as it starts. If you can open a terminal the person can see, you can run `codex` there instead; never choose for them. To open it again, run `open ~/.pokepop/trust/*.command`.

When they say it is done, check it yourself: start a short Codex task, for example `codex exec --skip-git-repo-check "Reply with ok"` in an empty folder, and run `pokepop status` while it runs. The session should be listed. If it is not, ask them to look at `/hooks` again.

Later: to update or connect another agent, run the install line again (Codex keeps its trust unless PokéPop's hooks change). To remove it: `sh ~/.pokepop/uninstall.sh` (add `--all` to also delete the companion's progress).

## If something is wrong

| What they see | What to check |
|---|---|
| No companion on screen | `pokepop status`. "No Pokémon chosen yet" means step 4 is still to do. If it says PokéPop is not running, start it with `pokepop`. If it runs but cannot be seen, it may be on another display. |
| It never reacts | The session was started before installing: start a new one. Then check the agent: `claude plugin list` should show `pokepop@pokepop` enabled; in Codex, `/hooks` should show the PokéPop hooks as trusted; for Cursor, `~/.cursor/hooks.json` should list PokéPop's `send.sh`. |
| It is not on screen, and `pokepop status` says it is hidden | Click the Poké Ball in the menu bar and choose Show, or run `pokepop wake`. |
| `pokepop: command not found` | Use `~/.pokepop/bin/pokepop`, or add `~/.local/bin` to their PATH. |
| A cloud agent never shows up | `pokepop status` must list it after its first report. Ask the agent to call report_status again; ask what it replied. "This PokéPop link no longer works" means the mailbox was deleted: run `pokepop connect <agent>` again and send the new message. Reports only show while PokéPop is running; ones sent while it was off arrive when it starts, within 24 hours. |
| No approval card, although the agent asks | The agent asks in its own window too, and either answer works. The card appears only while the companion is running and awake. |
| It shows a session that has ended | Sessions that end without saying so are cleared after a while. Restarting the companion clears them now. |

If none of this helps, collect the output of `pokepop status`, the version of each connected agent and `sw_vers -productVersion`, and help them open an issue on GitHub. Leave out anything private.
