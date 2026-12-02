# NoteNet

A social media app built around communities ("algorithms"), lenses, a monthly
MonoQuestion, TheTalk votes, LoveNotes and a messy-desk interface.

## What is in this repo

| File | What it is |
| --- | --- |
| `NoteNet.sql` | The original stored procedures (Deliverable #3). |
| `NoteNet_Part2.sql` | Roles seed, registration, mentions, Sticky Notes, moderation, reports, admin tools. |
| `NoteNet_Part3.sql` | Communities, lenses, name colors, chat rooms, MonoQuestion / Monoplace, TheTalk, LoveNote, desk settings, translation cache. |
| `social_media_schema.sql` | The base tables (your ERD). Run once, in an empty database. |
| `.github/workflows/deploy-database.yml` | Loads the SQL files into your hosted database from the Actions tab. |

Run order: `social_media_schema.sql`, then `NoteNet.sql`, `NoteNet_Part2.sql`, `NoteNet_Part3.sql`.
The last three can be run again at any time. The base schema should be run once.

## Loading the database (no installs)

1. Create a hosted Postgres database and copy its **direct** connection string.
2. In this repo: Settings > Secrets and variables > Actions > New repository secret.
   Name it `DATABASE_URL` and paste the connection string as the value.
3. Actions tab > Deploy database > Run workflow.
   Tick **load_base_schema** the first time only.

Never put the connection string in a file in this repo. The repo may be public; the secret is not.

## Still to build

Cloudflare Worker API, live chat (Durable Objects), translation (Workers AI), media uploads (R2),
the desk front end and the admin screens.
