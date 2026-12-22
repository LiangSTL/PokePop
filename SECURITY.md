# Security

Please report problems privately: on this repository's **Security** tab, choose **Report a vulnerability**.
Do not open a public issue. Only the latest version on `main` gets fixes.

- Events travel over `~/.pokepop/pet.sock`, which only your macOS user can open. They can contain prompts and file contents. PokéPop keeps them in memory only and has no network access of its own.
- **Allow once** lets Claude run exactly what the card shows. Read it first.
