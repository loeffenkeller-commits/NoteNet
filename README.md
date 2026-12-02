# NoteNet

NoteNet is a social media app built around communities, called **algorithms**, instead of a single global feed. Every post lives in exactly one algorithm, chosen by its author, and can carry as many **lenses** (renamed hashtags) as it likes. Once a month everyone answers the same **MonoQuestion**, votes in **TheTalk**, and can send one **LoveNote**.

This repository is the PostgreSQL database: tables, stored procedures, triggers and seed data. The app that sits on top of it (API and the messy-desk front end) is still to be built.

## What the database does

- **Accounts and roles:** registration (13+), login lookup, profiles, private accounts, follow requests, block, mute, suspend, delete and restore. Roles: `standard`, `child`, `guardian`, `admin`.
- **Posts and comments:** drafts, scheduled posts, edits with history, likes, reposts, replies, @mentions, Sticky Notes (bookmarks), full-text search, notifications.
- **Algorithms:** 83 communities, each with its own lens, color and chat room. Anyone can read and post anywhere. Related and opposite communities are linked, and search terms can point at several communities.
- **Lenses:** a post has one algorithm and many lenses. 30 language lenses are included. The last lens you used is your default.
- **Mixed feed:** pick several algorithms and scroll them together. Posts carrying a lens from another of your algorithms are boosted.
- **Name colors:** one color per algorithm, unlocked after a week of membership, one at a time, changeable once a month, lost after 4 months away.
- **Chat:** a public room plus one room per algorithm, with rate limiting. Messages can be reported and moderated.
- **MonoQuestion and Monoplace:** a monthly question for everyone, with a discussion space per algorithm and the Monoplace to answer it. The Monoplace is 18+ only, has no word filter, and is moderated through reports and admins.
- **TheTalk:** a monthly vote inside each algorithm (members of at least a week, one vote per account per month). The winner is recorded when the month closes.
- **LoveNote:** one heart per calendar month, anonymous or signed, never purchasable. The receiver speaks first. Adults and minors cannot exchange them, and a dating or married status limits notes to close friends. Admins can look up an anonymous sender, and every lookup is logged. LoveNotes are silent by default: the heart simply appears, with no bell notification.
- **Desk settings:** four UI modes (custom desk, standard desk, custom plain, standard plain), a saved desk layout, relationship status and close friends.
- **Translation:** a cache and a daily budget live in the database. The translating itself is done by the app.
- **Moderation:** reports for posts, comments, lenses, chat messages, Monoplace answers, LoveNotes and "wrong community" posts; a keyword filter for posts and comments (flag or auto-hide); a combined review queue; and an audit log.

## Files

| File | What it is |
| --- | --- |
| `social_media_schema.sql` | The base tables from the ERD. Run once, in an empty database. |
| `NoteNet.sql` | Original stored procedures (Deliverable #3). |
| `NoteNet_Part2.sql` | Roles, accounts, follow/block/mute, comment likes, search, reports, keyword filter, mentions, Sticky Notes, notifications, admin tools. |
| `NoteNet_Part3.sql` | Algorithms, lenses, name colors, chat, MonoQuestion, TheTalk, LoveNote, desk settings, translation cache, item reports. |
| `.github/workflows/deploy-database.yml` | Optional. Loads the SQL files into a hosted Postgres from GitHub. |

Run order: `social_media_schema.sql`, then `NoteNet.sql`, `NoteNet_Part2.sql`, `NoteNet_Part3.sql`. The last three are safe to run again. The base schema is run once.

Tested on PostgreSQL 16: a fresh load, a second run of the last three files, and an upgrade over earlier copies all finish with no errors.

## Setup with pgAdmin

1. Install PostgreSQL 16 (pgAdmin 4 comes with it) and open pgAdmin.
2. Connect to your server, then right-click **Databases > Create > Database** and name it `NoteNet`.
3. Right-click the new database and open **Query Tool**.
4. For each file in the run order above: click the folder icon (Open File), choose the file, click in the editor, and press **F5**. Each should end with `COMMIT` and "Query returned successfully".
5. Check it worked:

```sql
select
  (select count(*) from community) as communities,
  (select count(*) from role) as roles,
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public') as functions;
-- expect 83, 4, 232
```

If you loaded an earlier copy of these files, start again in a new empty database so no unused tables are left behind.

## Try it

```sql
-- two users (a placeholder hash is fine for a demo; the app hashes real passwords)
SELECT * FROM register_user('alice', 'alice@example.com', '$argon2id$v=19$m=65536,t=3$placeholderhash', '1990-05-05');
SELECT * FROM register_user('bob',   'bob@example.com',   '$argon2id$v=19$m=65536,t=3$placeholderhash', '1992-01-01');

-- browse the algorithms
SELECT community_id, name, category FROM get_communities() LIMIT 5;

-- alice joins Atheist and posts there; bob's mixed feed shows the post
SELECT join_community(1, find_community('atheist'));
SELECT * FROM create_community_post(1, find_community('atheist'), 'Hello NoteNet', '{}');
SELECT * FROM generate_mixed_feed(2) LIMIT 5;

-- alice sends bob an anonymous LoveNote
SELECT send_lovenote(1, 2, 'You make the desk feel warmer.', true);
SELECT note, is_anonymous FROM get_lovenotes_received(2);
```

## Function reference

Every function takes the acting user's id. Your backend must pass the **authenticated** user's id (see Security).

**Part 2**
- Accounts: `register_user`, `get_user_for_login`, `check_username_available`, `get_user_profile`, `update_profile`, `change_password`, `change_email`, `delete_account`, `restore_account`
- People: `follow_user`, `unfollow_user`, `respond_follow_request`, `get_follow_requests`, `get_followers`, `get_following`, `get_relationship`, `block_user`, `unblock_user`, `get_blocked_users`, `mute_user`, `unmute_user`, `get_muted_users`
- Comments: `like_comment`, `unlike_comment`, `get_comment_likes`, `edit_comment`, `delete_comment`, `restore_comment`
- Search: `search_posts`, `search_users`, `search_hashtags`, `suggest_mentions`
- Reports: `report_post`, `report_comment`
- Mentions and Sticky Notes: `get_mentions`, `add_sticky_note`, `update_sticky_note`, `remove_sticky_note`, `has_sticky_note`, `get_sticky_notes`
- Notifications: `get_notifications`, `get_unread_notification_count`, `mark_notification_read`, `mark_all_notifications_read`, `delete_notification`
- Admin: `suspend_user`, `unsuspend_user`, `set_user_role`, `get_suspended_users`, `get_moderation_queue`, `get_moderation_log`, `review_report`, `dismiss_reports`, `moderate_comment`, `get_flagged_comments`, `add_moderation_keyword`, `deactivate_moderation_keyword`, `get_moderation_keywords`, `rescan_content_for_keyword`, `get_keyword_matches`, `review_keyword_match`
- Scheduler: `publish_scheduled_posts`, `run_daily_maintenance`, `purge_deleted_accounts`

**Part 3**
- Algorithms: `get_communities`, `get_community`, `find_community`, `join_community`, `leave_community`, `get_my_communities`, `get_community_members`, `search_communities` (admin: `create_community`, `update_community`, `set_community_active`, `set_community_opposite`, `add_search_alias`, `remove_search_alias`, `get_search_aliases`)
- Lenses: `get_lens_picker`, `search_lenses`, `create_lens`, `get_post_defaults`, `set_post_lenses`, `get_post_lenses`, `get_lens_posts` (admin: `create_language_lens`)
- Posting and feeds: `create_community_post`, `move_post_to_community`, `report_wrong_community`, `get_community_posts`, `generate_mixed_feed`, `set_feed_communities`, `get_feed_communities`
- Name colors: `get_name_color_status`, `apply_name_color`, `clear_name_color`, `get_active_name_color`
- Chat: `get_community_rooms`, `can_send_chat`, `get_chat_messages`, `send_chat_message`, `delete_chat_message`
- MonoQuestion: `get_mono_question`, `get_mono_question_history`, `submit_monoplace_answer`, `get_monoplace_answers`, `delete_monoplace_answer` (admin: `set_mono_question`)
- TheTalk: `cast_thetalk_vote`, `retract_thetalk_vote`, `get_my_thetalk_vote`, `get_thetalk_standings`, `get_thetalk_winners` (admin: `admin_finalize_thetalk`)
- LoveNote: `can_send_lovenote`, `send_lovenote`, `get_lovenotes_received`, `get_lovenotes_sent`, `get_lovenote_messages`, `send_lovenote_message`, `close_lovenote`, `block_lovenote_sender` (admin: `admin_get_lovenote_sender`)
- Desk: `get_user_settings`, `update_user_settings`, `set_relationship_status`, `get_desk_profile`, `add_close_friend`, `remove_close_friend`, `get_close_friends`
- Translation: `get_translation_source`, `store_translation`, `translation_budget_left`, `record_translation_usage`, `get_post_language`
- Reports: `create_item_report`, `get_item_reports`, `moderate_item`, `dismiss_item_reports`, `get_item_moderation_log`
- Other: `get_rabbit_holes`, `run_part3_maintenance`, `get_notenet_settings`, `set_notenet_setting` (admin)

## Settings

Tunable values live in the `notenet_setting` table. Change them with `set_notenet_setting` (admin) or an `UPDATE`.

| Setting | Default | Meaning |
| --- | --- | --- |
| `chat_requires_name_color` | `true` | Community chat needs that community's name color switched on. |
| `name_color_min_days` | `7` | Days of membership before a name color unlocks. |
| `name_color_lapse_months` | `4` | Months away before a name color is lost. |
| `thetalk_min_member_days` | `7` | Days of membership needed to vote or be voted for in TheTalk. |
| `post_move_minutes` | `15` | How long an author can move a post to another algorithm. |
| `chat_rate_limit_per_minute` | `15` | Chat messages allowed per user per minute. |
| `translation_daily_limit` | `2500` | Translations the app may make per day. |
| `lovenote_notifies` | `false` | Also send a bell notification for LoveNotes. |

"Once a month" always means a calendar month in UTC.

## Scheduled jobs

If the `pg_cron` extension is available the scripts schedule themselves. Otherwise (for example on a local install) call these yourself:

| Function | How often |
| --- | --- |
| `publish_scheduled_posts()` | every minute |
| `run_daily_maintenance()` | once a day |
| `run_part3_maintenance()` | once a day (closes finished TheTalk months, prunes old translation cache and usage rows) |

## Security

Like the original file, these functions trust the user ids they are given. Call them only from a trusted backend that has already authenticated the caller. Hash passwords in the backend (argon2, bcrypt or PBKDF2); the database only stores and returns the hash, and `get_user_for_login` returns it, so never expose that to a browser.

## Optional: load a hosted database from GitHub

The workflow in `.github/workflows/deploy-database.yml` runs the SQL files against a hosted Postgres without installing anything.

1. Create a hosted Postgres database and copy its **direct** connection string.
2. Repository **Settings > Secrets and variables > Actions > New repository secret**: name `DATABASE_URL`, value the connection string.
3. **Actions > Deploy database > Run workflow**. Tick `load_base_schema` the first time only.

Never put the connection string in a file in this repository.

## Still to build

Cloudflare Worker API, live chat (Durable Objects), translation (Workers AI), media uploads (R2), the desk front end and the admin screens.
