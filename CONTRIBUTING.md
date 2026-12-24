# Contributing

Bug reports, translations and pull requests are welcome.

- For a larger change, open an issue first, so the approach is agreed before you write the code.
- `swift test` must pass. Tests use throwaway folders; they never touch your game.
- Say which Mac and macOS version you tried a change on. Most problems here show up on one kind of Mac only.
- Anything that touches Wine goes in `Resources/*.sh`, with the reason next to the line. A workaround nobody can explain later cannot be removed later.
- Setup only downloads files that are pinned by SHA-256 in `Resources/components.sh`. Link to the official source of a new component and add it to `THIRD_PARTY.md`.
- Do not add game files, mod files or art from the game.

## Translations

Each language is one file: `Resources/<language>.lproj/Localizable.strings`. The left side is the English text; translate the right side and keep placeholders such as `%@` and `%lld`. Short sentences fit the app best. To add a language, copy the `en.lproj` folder and translate it. After changing a sentence in the code, run `scripts/strings.py`; `swift test` reports missing lines and broken placeholders.

The translations are machine-made and no native speaker has checked them yet. If yours reads badly, a correction is as welcome as code.

## Mods that crash on a Mac

If a mod works on Windows and crashes here, use the **Mod on Mac** issue form. Confirmed ones go into `KnownIssues` in `Sources/BannerlordKit/LoadOrder.swift`, by version, so an update clears the warning.

To report a security problem, follow [SECURITY.md](SECURITY.md) instead of opening an issue. This project follows a [code of conduct](CODE_OF_CONDUCT.md).

Contributions are licensed under the [Apache License, Version 2.0](LICENSE), like the rest of the project.
