# Privacy

PokéPop runs on your Mac. This page says what leaves it, and when.

## Coding agents on your Mac

Claude Code, Codex and Cursor send their session events to PokéPop through a socket in `~/.pokepop` that only your user can open. The events stay in memory and are never sent anywhere. Your companion's progress is saved in `~/.pokepop`, signed with a key in your login keychain.

## Artwork

The first time a Pokémon is shown, PokéPop downloads its artwork from the SpriteCollab repository on GitHub, and the first time it cries, its cry from Pokémon Showdown. Those sites see an ordinary download request. When a cloud agent first shows up and its app is not installed, PokéPop downloads that agent's logo from the agent's own website once (kept in `~/.pokepop/logos`).

## Cloud agents, only if you connect one

Muse, Grok Bot, ChatGPT and other agents that run in the cloud cannot reach your Mac, so they report through the PokéPop relay at `https://liang-song.com/pokepop`. Connecting one (`pokepop connect <agent>`) creates a mailbox there.

What the relay stores:

- **Your mailbox:** a random id and two random keys, stored only as one-way hashes. One key lets agents post reports, the other lets your Mac collect them. No name, email or account.
- **Reports waiting for your Mac:** the agent's name, a status (working, done, needs you, failed) and the task in a few words, as your agent wrote it.

How long:

- A report is deleted as soon as PokéPop on your Mac collects it, usually within seconds.
- A report nobody collects is deleted after 24 hours.
- A mailbox nobody has checked for 90 days is deleted.
- `pokepop disconnect cloud`, or uninstalling PokéPop, deletes your mailbox at once.

What it never sees: your conversations, files, or anything else the agent works with; only the short report above. The relay cannot send anything to your Mac: PokéPop only collects from it.

The hosting provider (Railway) keeps ordinary request logs, such as time, address and path, for a limited time. Report text is not logged.

Reports from cloud agents never earn experience, and they cannot ask for approvals on the companion.

## Your own relay

The relay is open source, in [relay/](relay/). Run it on your own server and connect with `pokepop connect <agent> --relay https://your-server/pokepop`.

## Contact

Questions, or a request to delete something: open an issue on GitHub.
