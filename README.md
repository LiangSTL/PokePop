# PokéPop

**One Pokémon. All your agents.**

Watch your agents work and your Pokémon grow. Free & open source.

<a href="https://x.com/liang_song_"><img src="https://img.shields.io/badge/Made_by_Liang-%40liang__song__-17452e?logo=x&logoColor=white&labelColor=000000" alt="Made by Liang, @liang_song_ on X"></a>

Choose your Pokémon from almost a thousand, and it lives on your Mac desktop, keeping watch over Claude Code, Codex, Cursor and cloud agents like Muse and Grok Bot. See what every agent is doing, answer their requests without switching windows, and raise your Pokémon from an egg as you build.

<a href="docs/demo.mp4"><img src="docs/demo.gif" width="100%" alt="An egg hatches into Pichu on a Mac desktop. Pichu acts out a Claude Code task, shows a permission request that is allowed with one click, lists sessions from Claude Code, Codex and Cursor, celebrates when they finish, and asks before evolving into Pikachu."></a>

<sub>Demo with made-up agent events. Growth that takes weeks is sped up to seconds. <a href="docs/demo.mp4">Watch it with sound</a>.</sub>

## Get it

Ask your coding agent:

> Set up PokéPop from github.com/LiangSTL/PokePop

Or paste this into Terminal:

```sh
curl -fsSL https://github.com/LiangSTL/PokePop/raw/main/install.sh | sh
```

It runs on macOS 14 or later and connects every supported agent it finds. Codex asks you to trust new hooks once, and the installer takes you there. See [install options](#install-options) for more.

## Choose your Pokémon

<img src="docs/choose.png" width="520" alt="Twelve of the Pokémon you can choose: Pikachu, Bulbasaur, Charmander, Squirtle, Eevee, Gengar, Snorlax, Treecko, Gardevoir, Lucario, Mimikyu and Sprigatito.">

<sub>Artwork from <a href="https://github.com/PMDCollab/SpriteCollab">SpriteCollab</a>, credited <a href="#artwork-and-license">below</a>.</sub>

988 Pokémon from every region, with more than 3,000 forms and shinies. Tell your agent a name, in any language, or what it should be like ("something small and fiery", "a sleepy one that's huge"), and it finds a few that fit: it knows every Pokémon's types, colour, shape, size and Pokédex category.

Every Pokémon you raise keeps its own level, so you can change your mind any time: right-click and pick **Hatch a New Pokémon…** to search by name, type, colour or Pokédex number, and **My Pokémon** brings any of them back.

## Start with an egg

Every adventure starts with an egg. The Pokémon you choose appears on your desktop as an egg, and hatches ten minutes later, once your agents have finished a little real work. From then on, every finished task, every minute of work and every request you answer earns experience. Your Pokémon levels up alongside your projects, and when it is ready to evolve, it asks first. Say **Evolve**, or **Not now** and it asks again at the next level.

Some lines branch and let you choose, like Eevee's. Some never evolve, like Tauros. Only work your agents really do counts, up to a daily limit for each Pokémon, so there is no clicking your way to Charizard: it is at least 18 days of real work away.

The numbers are in [Growing up](#growing-up).

## One companion. All your agents.

<img src="docs/sessions.png" width="440" alt="A level 10 session list: portfolio-site in Cursor needs approval, trail-notes in Claude Code stopped on an error, Muse is planning a weekend in Kyoto, recipe-box in Codex is running a command, and Grok Bot and weather-app have finished, each with its task.">

One Pokémon looks after every session. Click it to see them all: which agent, which project, what you asked for, and whether it is working, waiting on you, stopped on an error or finished. Whatever needs you sits at the top, and idle sessions fold into one line.

Apart from answering requests, you reply to your agents where you always do. PokéPop just makes sure you know when to.

## See your agents come to life

Your Pokémon acts out whatever your agents are doing, so a glance at the corner of your screen tells you how things are going.

| When an agent | Your Pokémon |
|---|---|
| Thinks | looks up, thinking it over |
| Reads or searches the code | walks around and looks up |
| Edits files | attacks |
| Runs a command | walks along |
| Needs your OK or asks you something | hops in surprise |
| Hits an error | winces |
| Finishes | celebrates with confetti, then strikes a pose |
| Has had nothing to do for five minutes | falls asleep |

When several agents are busy, whatever needs you comes first. It cries too, softly, when an agent needs you, when it levels up and when it evolves. Double-click it any time to hear its cry.

## When your agents need you, your Pokémon tells you

<img src="docs/approve.png" width="420" alt="A dialogue box above an egg: Claude wants to run a command in api-server, npm run build with dangerouslyDisableSandbox: true, and the buttons Allow once, Deny and Open Claude.">

When an agent wants to run something, the whole request appears in a dialogue box above your Pokémon, exactly as the agent sent it, flags and all. Choose **Allow once** or **Deny**, or **Open Claude** to answer in the agent's own window instead.

PokéPop never answers for you. Nothing runs until you click, and if PokéPop isn't running, your agents ask you the usual way.

- **Claude Code and Codex**: the requests they would have asked you anyway come to your Pokémon.
- **Cursor**: while PokéPop is running, every shell command and MCP tool call waits for your answer on your Pokémon.
- **Questions**: when an agent asks you something, your Pokémon lets you know. You answer it in the agent.

## Make it yours

<img src="docs/skins.png" width="640" alt="The same Pikachu level card in eight dialogue frames: Pure White, Kanto, Hoenn, Sinnoh, Unova, Alola, Galar and Paldea.">

Pick the dialogue frame you grew up with. There are eight: Pure White, and one for each region from Kanto to Paldea.

## Works with

| Agent | Sessions on your Pokémon | Answer from your Pokémon |
|---|---|---|
| Claude Code | Yes | Requests Claude Code would ask you |
| Codex, in the CLI and the ChatGPT app | Yes | Requests Codex would ask you |
| Cursor (Finder may call it Grok Build) | Yes | Every shell command and MCP tool call |
| Muse, Grok Bot, Hermes, OpenClaw, ChatGPT, Claude, Gemini, Manus, Poke, Hark, Instinct, Wabi, Perplexity, Lindy, Genspark, Copilot, Turnstone, and any other agent that can use an MCP server | Yes, through the relay | No, they ask in their own apps |

Sessions you start after installing show up.

<img src="docs/agents.png" width="680" alt="The agents PokéPop knows, each with its logo">

Agents that run in the cloud cannot reach your Mac, so they report to a small relay over MCP and your Pokémon collects their reports. Run `pokepop connect` to see them, then `pokepop connect muse` (or `grokbot`, `chatgpt`...): it prints one message to send the agent. Most agents connect themselves from that message (tested with Muse and Grok Bot); ChatGPT, Claude and Perplexity need the link added in their settings first: in ChatGPT as a custom MCP server under Plugins, in Claude as a custom connector. For ChatGPT and Claude it also prints instructions to put in their settings, so every new chat reports, not just the one the message was sent in. Cloud agents earn no experience. `pokepop disconnect cloud` undoes it.

## Install options

- **Ask your agent.** It follows [SETUP.md](SETUP.md): it asks which Pokémon you want, installs, shows you its egg, then asks which agents you use and connects them.
- **Terminal.** The line above downloads a ready-made build (no Xcode needed), connects your agents, and starts PokéPop now and at login. Then choose your Pokémon: tell your agent, or click the Poké Ball in the menu bar.
- **Only some agents:** `curl -fsSL … | sh -s -- --claude --codex` (also `--cursor`).
- **No agents yet:** `--no-agents` installs only PokéPop; run it again with agent flags later.
- **Not at login:** add `--no-login`.
- **Codex hooks:** Codex runs new hooks only after you trust them, and PokéPop never does that for you. The installer opens Codex in a Terminal window, where Codex asks to review the new hooks: press 2, Trust all and continue.
- **Update:** run the same line again.
- **Remove:** `sh ~/.pokepop/uninstall.sh`

## Using it

- **Click** to see your level and every session. **Double-click** to hear its cry. **Drag** it anywhere.
- **Right-click** for My Pokémon, Hatch a New Pokémon…, Dialogue Skin, Sounds, Sleep, Hide and Quit. **Evolve** appears there when it is ready.
- **Sleep** naps in place and **Hide** takes it off the screen, for an hour or until an agent needs you. While it is away for the hour, requests go straight back to the agent.
- **Sounds** picks which moments it cries at, adds finished tasks (off at first), or mutes everything. It cries at most once every 20 seconds.
- The **Poké Ball** in the menu bar brings it to you, wakes it, puts it to sleep, hides it or mutes it.
- From Terminal:

      pokepop status        # every session
      pokepop wake          # bring it back
      pokepop find "eevee"            # or a description: pokepop find "small pink fairy"
      pokepop choose 0143
      pokepop credits Gengar
      pokepop growth        # every line you have raised

## Growing up

| What happened | Experience |
|---|---|
| Your first session of the day | 5 |
| A finished turn | 10, plus 1 for each minute of work, up to 30 |
| A request you answer on your Pokémon | 2 |
| Daily limit | 300 per Pokémon |

Interrupted or failed turns earn nothing.

| Line | Hatches | Then |
|---|---|---|
| Three stages, like Charmander | level 2, after 10 minutes | second stage at level 10, third at level 20 |
| Two stages, like Cubone | level 2, after 10 minutes | second stage at level 15 |
| One stage, like Tauros | level 2, after 10 minutes | levels only |

Only events that a real agent process sent count, never anything typed by hand or played by the demo. Progress is signed with a key in your login keychain, so an edited save is ignored.

## Privacy and security

- Agents send events to PokéPop through a socket in `~/.pokepop`. Sessions stay in memory on your Mac.
- If PokéPop isn't running, the hook returns at once and your agent carries on as before.
- Every request is shown in full, and nothing is approved without your click.
- Only if you connect a cloud agent: its reports (the agent's name, a status and the task in a few words) pass through the relay at liang-song.com/pokepop and are deleted as soon as your Mac collects them, or after 24 hours. Your Mac only reads from the relay; nothing there can reach your computer. See [PRIVACY.md](PRIVACY.md), or [run your own relay](relay/README.md).
- Network use: the installer downloads PokéPop from this repository's releases and evolution and Pokédex data from PokeAPI. Artwork comes from SpriteCollab's GitHub the first time a Pokémon is shown, and its cry from Pokémon Showdown the first time it cries. Nothing else leaves your computer.
- Found a problem? See [SECURITY.md](SECURITY.md).

## Artwork and license

The code is under the [Apache 2.0 license](LICENSE). The artwork is not part of PokéPop: it comes from [SpriteCollab](https://github.com/PMDCollab/SpriteCollab), mostly under CC BY-NC 4.0, with each record's artists and terms listed by `pokepop credits <name>` and in `~/.pokepop/SpriteCollab-master`. Evolution lines and the traits used to search by description come from [PokeAPI](https://github.com/PokeAPI/pokeapi). Cries are not part of PokéPop either: each is downloaded from [Pokémon Showdown](https://play.pokemonshowdown.com) when first needed and kept in `~/.pokepop/cries`. Pokémon and the original designs belong to their rights holders. PokéPop is a fan project and is not affiliated with them.

[Pixelify Sans](https://github.com/google/fonts/tree/main/ofl/pixelifysans) is included under the [SIL Open Font License](Sources/PokePop/Fonts/OFL.txt).

## Develop

You need Xcode or its command line tools (`xcode-select --install`).

    git clone https://github.com/LiangSTL/PokePop && cd PokePop
    ./install.sh                 # builds from this checkout instead of downloading
    swift test
    POKEPOP_SOCKET=/tmp/pokepop-test.sock swift run pokepop selftest .build/local
    ./demo.sh                    # plays every state on a running companion

The self-test clicks and drags a real window, so give it its own socket. Pushing a tag like `v0.2.0` publishes a ready-made build that the one-line install downloads.

Coming from AgentPet? Run the installer once: `~/.pokepop` links to `~/.agentpet`, so your companion, choices and progress carry over.

See [CONTRIBUTING.md](CONTRIBUTING.md) to help out, and [SETUP.md](SETUP.md) for the guide agents follow.
