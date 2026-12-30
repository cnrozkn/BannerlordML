# Nexus Mods

What the app does with Nexus Mods today, and what it must not do before Nexus has registered it.

## In every build

- **Search, updates and recognising files** use the public query service, `https://api.nexusmods.com/v2/graphql`. It needs no account. Every request says which application and version asks, as the [API Acceptable Use Policy](https://help.nexusmods.com/article/114-api-acceptable-use-policy) wants.
- **Downloading** happens on nexusmods.com, in the person's browser. *Get it* opens the mod's files page. The app then watches the Downloads folder for a file with that mod's number in its name and installs it once it is complete. After an hour it stops waiting.
- **What is sent:** search words, the numbers of mods installed by hand, and the MD5 fingerprint of an archive that is being installed. *Settings → Look for mod updates on Nexus* turns the last two off.

## Only in test builds

Signing in, and *Mod manager download* buttons. The policy asks for registration before the public uses either.

```bash
NEXUS_TEST=1 scripts/build-app.sh      # for this Mac
NEXUS_TEST=1 scripts/package.sh        # dist/BannerlordML-nexus-test.dmg, which opens on any Mac
```

Such a build opens its main window without the game being installed, so all this can be tried on any Mac. Do not publish it.

**Signing in** follows Nexus' [guide for OAuth 2.0 with PKCE](https://modding.wiki/en/api/oauth2-guide). [NexusAccount.swift](../Sources/BannerlordKit/NexusAccount.swift) holds all of it.

| | |
|---|---|
| Kind of application | public, without a secret |
| Client ID | `bannerlordml` (what we ask for; `NexusSignIn.client` if Nexus chooses another) |
| Callback | `bannerlordml://nexus/callback` |
| Scope | none |

- The sign-in page opens in the person's own browser through macOS' `ASWebAuthenticationSession`. The app never sees the password, and no other app can take the answer.
- The two tokens stay in the person's keychain. The access token is renewed when it has run out or Nexus turns it away. If Nexus answers 400 or 401 to that, the person is signed out here; any other error signs nobody out.
- *Sign out* deletes both and tells Nexus to revoke them.

**Downloading.** The button opens an `nxm://` link. The app asks `v1/…/download_link.json` with the access token and the link's own `key` and `expires`, so people without Premium still start every download on the site. Links for other games go on to the mod manager that had them before. If there is one, *Settings* also asks which app should open the links.

**Without Nexus:** `Tests/StandIns/nexus.py` plays its part on this Mac, for the tests and for a build with `NEXUS_SERVER=http://127.0.0.1:8000`.

## To get there

1. Nexus registers the app. If the client ID is not `bannerlordml`, change it in one place.
2. Try a real sign-in and a real download.
3. Move the `nxm` entry in `scripts/build-app.sh` into every build and drop `NexusDesk.isOn`.
