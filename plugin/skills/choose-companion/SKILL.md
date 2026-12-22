---
name: choose-companion
description: Help someone choose, find, browse or change their PokePop Pokémon companion.
---

# Choose a Pokémon

If `pokepop` is unavailable on PATH, use `~/.pokepop/bin/pokepop`.

1. Ask for a Pokémon, a favourite type or a visual preference if the person has given no clues.
2. Search the local catalog with `pokepop find "<name or form>"`. Translate names to English when needed. For broader preferences, use your knowledge of Pokémon to suggest names and verify them against the catalog.
3. Prefer entries with full-body artwork. Use the exact numeric path from `pokepop list --json` for forms. Explain when a choice has portraits only.
4. Compare a short list with `pokepop sheet <temporary file>.png <id> <id> <id>`. Inspect the picture, show it locally and recommend a match in the person's language. Keep generated pictures out of Git.
5. Once they pick, run `pokepop choose <id>`. It prints the whole line: every companion starts as an egg, and choosing a later stage, such as Charizard, means growing into it. Tell them this. A running pet changes within a second. Artist records are available through `pokepop credits <id>`.

Only offer Pokémon in the local catalog. If the library is missing, explain how to configure the local SpriteCollab folder.
