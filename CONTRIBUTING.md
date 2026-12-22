# Contributing

Issues and pull requests are welcome. For anything large, open an issue first.

```bash
swift build
swift test
```

The tests need no keys and no network. Add one for any behaviour you change.

The catalog comes from a local SpriteCollab checkout. Use synthetic XML and JSON fixtures for tests.
Keep all artwork and generated previews outside Git. See the [development commands](README.md#develop) for visual checks.

[AGENTS.md](AGENTS.md) describes how the code fits together.

By contributing, you agree that your work is licensed under Apache 2.0.
