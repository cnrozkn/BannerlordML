# Translating mods

Most mods speak only English. The app has macOS translate them into the language the game is set to: on this Mac, without an account and for free. No text leaves the Mac. If macOS does not have the language yet, it asks once whether to download it. It needs macOS 26 or later and the [fast engine](engine.md).

## What is translated

The game writes its texts as `{=id}English text` and looks the id up in the player's language. The app collects these from a mod's programs, the names of its settings included, and from its XML files (`ModTexts`). It leaves out

- what the mod, the game or another mod already has in that language,
- texts without an id, which the game never looks up. Some mods greet you in English for this reason,
- what things are called in XML files. A sword's or a soldier's name alone says too little: "Seasoned Wolf" came back as a spiced one.

## How it stays readable

A general translator does not know the game. Four rules (`Interpreter`) make up for that:

1. **The game's own words.** "Your party has no food left" came back in Turkish as a political party, in French as a celebration. So the game's word goes into the English sentence first: "Your *birlik* has no food left". The translator keeps it and inflects it: "Birliğinizde yiyecek kalmadı". The words in `Interpreter.terms` were found by comparing the game's English with its other languages. A word is only in there if a test sentence was wrong without it and right with it. Words that mean something else in mods than elsewhere are replaced by plainer ones, so that nobody trains with vanilla. Short texts the game has itself, such as "Cancel", are taken from the game, unless it translates them in more than one way.
2. **Nothing gets lost.** Texts carry names the game fills in, such as `{HERO}`. An answer in which one is missing, doubled or changed is asked for again in another form, and then thrown away. Choices such as `{?PLAYER.GENDER}her{?}his{\?}` are translated as two sentences, lines one by one.
3. **Short texts must survive the way back.** One or two words are translated back into English, and dropped if the meaning has moved (`Interpreter.farthest`). Better English than wrong.
4. **Turkish endings are left to the game.** `{TOWN}'dan` becomes `{TOWN}'{.den}`, and the game picks the ending that fits the name.

What does not pass stays English. In the mods we tried that was about one text in ten.

## How the game gets it

The translations are in `translations/<language>.json` in the app's folder. Before each start the app writes those the current mods need into `translations/game`, laid out like a mod's language folder. `Runtime.cs` puts that folder first in the list the game reads its languages from, so what a mod says itself counts. It is no module: neither the module list nor a save knows of it, and neither the game's nor the mods' files are touched.

A text is translated again when the mod changes its English, and all of them when `Translations.rules` goes up. **Stop** only pauses: what is done stays in the game. **Settings → Translate mods** turns it off.

## Improving it

If you play in one of these languages and a term is wrong, `Interpreter.terms` is the place: one English word, one word the game uses. Corrections are welcome.
