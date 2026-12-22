# PokéPop

One pixel companion on the Mac desktop that shows the state of every Claude Code session and can answer permission requests.

## When someone asks you to set this up

Follow [SETUP.md](SETUP.md) from top to bottom. It says what to check, what to ask the person and what to run.

## When you change the code

- `Sources/PetCore/Growth.swift` turns hook events into experience and stages, `Lineage.swift` builds evolution lines, and `Sources/PokePop/Growing.swift` checks that an event came from a real agent and saves the signed progress. Experience must come only from events a real agent sent, within the daily cap. Never add a way to set points directly.

- Tests: `swift test`. After changing the window, also run the `selftest` command from the README and look at the pictures it saves.
- `Sources/PetCore/PetState.swift` merges hook events into one mood. `Catalog.swift` lists the companions and searches them; `Traits.swift` reads what each Pokémon is like (types, colour, shape, size, category, names in other languages) so agents can choose from a description.
- `Sources/PokePop/HookServer.swift` receives events, `PetView.swift` is the interface, `Creature.swift` and `Species.swift` draw.
- `plugin/` is the Claude Code plugin: the hooks and the skill.
- After changing a drawing, run `pokepop sheet docs/companions.png` and `pokepop moods lampsnail docs/moods.png`, then look at both.
- Always show the whole request on the approval card. Never approve anything without a click, and never let a missing pet hold up Claude.
- Write everything in English.
