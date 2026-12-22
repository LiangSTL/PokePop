---
name: choose-companion
description: Help someone choose, find, browse or change their PokéPop Pokémon companion, from a name or from a description of what they would like.
---

# Choose a Pokémon

If `pokepop` is unavailable on PATH, use `~/.pokepop/bin/pokepop`.

Nothing appears on the desktop until a Pokémon is chosen. The egg appears the moment it is.

1. If they have not said yet, ask what they would like, as an open question with no options to pick from: a Pokémon's name, or what it should be like (cute, cool, small, a colour, a type, an animal, a mood). Reply in their language.
2. Turn the answer into candidates.
   - **A name**, in any language: `pokepop find "<name>"`. Names in Japanese, Chinese, Korean, French, German, Spanish and Italian work too.
   - **A description**: translate it into the words the catalog knows and search with them, for example `pokepop find "small pink fairy"`. It knows types (fire, water, grass, electric, ghost, dragon, fairy...), colours (black, blue, brown, gray, green, pink, purple, red, white, yellow), shapes (quadruped for four legs, wings, ball for just a head, upright, humanoid, squiggle, fish, blob, legs, arms, tentacles, heads, bug, armor), habitats (cave, forest, grassland, mountain, sea, urban, waters edge, rough terrain), sizes (tiny, small, medium, large, huge, from height), its category ("mouse", "fox", "puppy", "shadow") and legendary, mythical or baby. Every word must match, so drop words if nothing is found. Feelings such as "cute" or "cool" are not in the data: use your own knowledge of Pokémon to turn them into traits or names, then check those against the catalog.
   - `pokepop find "<words>" --json` gives each match's traits: types, colour, shape, habitat, size, height, weight, category, generation and its name in other languages. `pokepop list --json` gives every Pokémon with the same fields. Traits describe each species' usual form.
3. Pick three or four that fit best. Prefer a species' first stage only if they asked for a baby or a small one; otherwise choose the Pokémon they will enjoy most, and say what it grows into.
4. Show them side by side: `pokepop sheet <temporary file>.png <id> <id> <id>`. Look at the picture yourself, show it, and recommend one in a sentence. Keep generated pictures out of Git.
5. Once they pick (or tell you to choose), run `pokepop choose <id>`. Use the exact path from `find` for a form, such as `0037/0001` for Alolan Vulpix. It prints the whole line. Tell them, briefly:
   - Every Pokémon starts as an egg, even a grown one like Charizard: choosing it means growing into it.
   - The egg hatches after ten minutes, once their agents have done a little real work.
   - Each later stage asks before evolving.

Only offer Pokémon in the local catalog. If the library is missing, explain how to configure the local SpriteCollab folder. Artist records are available through `pokepop credits <id>`.
