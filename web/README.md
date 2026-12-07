# NoteNet web prototype

A front end that runs on its own with fake data, so the screens can be judged before the database is wired in.
Open `index.html` in any browser. Nothing else is needed.

## The tabs

| Tab | World | Holds |
| --- | --- | --- |
| Desk | A desk seen from above with sticky notes, photos, a lamp, and nick-nacks you choose | Your mixed feed |
| Views | A full-width library. Birch in daylight, dark oak at night. Your own shelf carries your name | Every view, as a book on a shelf. Politics sits in a small cupboard at the bottom |
| Chat | A grandmother's mail and writing desk | Chat rooms, as envelopes in pigeonholes |
| Events | A lawn. Sunlit by day, moonlit and full of fireflies at night | MonoQuestion (chalkboard), TheTalk (notice board), Monoplace (18+ tent) |
| Me | A phone on a table that slides in, then fills the screen | Settings, as real pages on the phone |

Day or night is chosen in Me, under Appearance. Auto follows the device.

### Desk tools

Organizing is manual and always undoable, never automatic. The tools sit in the desk toolbar:

- **Tidy**: straighten the notes, line them up (newest first or most liked first), or pile them by topic. Undo puts everything back.
- **Nick-nacks**: add or remove small objects (dice, paperweight, rubber duck, cactus, desk bell, photo frame). Which ones are on the desk is saved.
- **Zoom out**: shows the whole desk at once.

### Making a book

A book is a group chat. "Make a book" (a blank book on your shelf in Views) asks for a name, a cover color,
whether it is invite only or open, and who to invite. It then appears on your shelf and as an envelope in Chat.
In this prototype books are saved in the browser only (`nn.state.books`, up to 12).

**The database cannot hold these yet.** `chat_room.kind` only allows `public`, `community`, `monoquestion` and `thetalk`.
Real group chats need a new kind (for example `group`) and a member and invite table. That SQL has not been written,
and the existing schema is unchanged.

## Files

- `src/` is the source. `data_fake.js` is the fake data, `api.js` is the layer the screens call, `desktools.js` is the desk toolbar.
- `build.py` joins `src/` into the single file `index.html`. Run `python3 build.py` after editing.
- `index.html` is the built file. It carries its fonts inside it.

## Connecting the real database

Every function on `NN.api` in `src/api.js` returns a Promise. Replace the body of each with a call to the
backend (a Cloudflare Worker), which calls the database functions. The screens do not change.
The backend must pass the signed-in user's id, hash passwords itself, and never send a password hash to the browser.
No connection string ever goes in this folder. It lives only in the `DATABASE_URL` secret.

## Fonts

Bitter, Archivo Black and Nothing You Could Do are embedded as subsets under the SIL Open Font License 1.1.
Nothing You Could Do is by Kimberly Geswein.
