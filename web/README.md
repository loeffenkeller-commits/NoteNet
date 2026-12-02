# NoteNet web prototype

A front end that runs on its own with fake data, so the screens can be judged before the database is wired in.
Open `index.html` in any browser. Nothing else is needed.

## The four tabs

| Tab | World | Holds |
| --- | --- | --- |
| Desk | A desk seen from above with sticky notes, photos, a lamp | Your mixed feed |
| Views | A library. Birch in daylight, dark oak at night | Every view, as a book on a shelf |
| Chat | A grandmother's mail and writing desk | Chat rooms, as envelopes in pigeonholes |
| Events | A lawn. Sunlit by day, moonlit and full of fireflies at night | MonoQuestion (chalkboard), TheTalk (notice board), Monoplace (18+ tent) |
| Me | A phone on a table that slides in, then fills the screen | Settings, as real pages on the phone |

Day or night is chosen in Me, under Appearance. Auto follows the device.

## Files

- `src/` is the source. `data_fake.js` is the fake data, `api.js` is the layer the screens call.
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
