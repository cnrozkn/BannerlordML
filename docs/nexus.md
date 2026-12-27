# Nexus Mods

What the app does with Nexus Mods today, and what it must not do before Nexus has registered it.

## In every build

- **Search, updates and recognising files** use the public query service, `https://api.nexusmods.com/v2/graphql`. It needs no account. Every request says which application and version asks, as the [API Acceptable Use Policy](https://help.nexusmods.com/article/114-api-acceptable-use-policy) wants.
- **Downloading** happens on nexusmods.com, in the person's browser. *Get it* opens the mod's files page. The app then watches the Downloads folder for a file with that mod's number in its name and installs it once it is complete. After an hour it stops waiting.
- **What is sent:** search words, the numbers of mods installed by hand, and the MD5 fingerprint of an archive that is being installed. *Settings → Look for mod updates on Nexus* turns the last two off.

## Only in test builds

*Mod manager download* buttons open `nxm://` links. Turning one into a file needs an API key. The policy tolerates personal keys while an application is being tested and asks for registration before the public uses it.

```bash
NEXUS_TEST=1 scripts/build-app.sh
```

Such a build takes `nxm://` links, has a field for a personal API key in Settings (kept in the keychain) and passes links for other games on to the mod manager that handled them before. It opens its main window without the game being installed, so the links can be tried on any Mac. Do not publish it.

## To get there

1. Send a test build and the source to support@nexusmods.com and ask for registration.
2. Nexus assigns the application a name for its sign-in service. Replace the key field with that sign-in.
3. Move the `nxm` entry in `scripts/build-app.sh` into every build, but let people choose whether this app opens those links.
