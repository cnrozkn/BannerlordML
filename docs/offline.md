# Playing without the internet

Steam has an offline mode, but it normally asks for it in a window, and only after it has failed to connect. The app decides before Steam starts.

1. `engine.sh` asks the address Steam uses for its own connection test. The network gets up to eight seconds, because a Mac needs a moment after the lid was opened.
2. With a network, Steam starts as usual. If it cannot reach its servers, which happens in schools and companies, the app goes on with step 3 instead of waiting. If the servers answered and refused, somebody has to sign in, and the app says so.
3. Without one, `WantsOfflineMode` and `SkipOfflineModeWarning` are set to 1 in Steam's `config/loginusers.vdf` while Steam is closed. Steam then finds the account it knows from last time and lets the game run, Workshop mods included. Every start sets both values, so Steam never stays offline by accident.

A Steam that is signed in is left alone, whatever the network check says.

## Saves

Steam uploads saves to its cloud when it is online. After a game played offline the app looks for the network once more, and if it is there, starts Steam online for a moment so that the saves can go. Otherwise that happens the next time you play.

If you play on another computer in between, both have newer saves, and Steam asks which ones to keep. The app keeps a copy of your saves before every start, whichever you pick.

Tested: starting offline, going back online after the game, and Steam comparing the saves with its cloud then. Not tested yet: the question about two newer saves.

## What it needs

You have to have played once with a connection, with Steam remembering your account. An update that is waiting does not stop you: it cannot arrive, and the files are complete.
