-- ============================================================
-- NoteNet: Part 2 - Missing Features
-- PostgreSQL / PLpgSQL
--
-- Run AFTER social_media_schema.sql and NoteNet.sql (Deliverable #3),
-- in the same database. Safe to re-run: tables/columns/indexes use
-- IF NOT EXISTS, functions use CREATE OR REPLACE, triggers are dropped
-- and recreated.
--
-- WHAT THIS FILE ADDS
--    1. Follow / unfollow / follow requests (private accounts),
--       block / unblock, mute / unmute, follower and following lists
--    2. Comment likes, comment edit / delete / restore
--    3. User accounts: register, login lookup, profiles, profile update,
--       password / e-mail change, delete / restore / purge account,
--       suspend / unsuspend, set role
--    4. Search: posts, users, hashtags (+ GIN indexes)
--    5. User-submitted reports (posts AND comments), report review,
--       comment moderation, one combined moderation queue, audit log
--    6. Keyword filtering (flag or auto-hide) for posts and comments
--    7. @mentions (with notifications)
--    8. Sticky Notes (bookmarks)
--    9. Notification reading (list, unread count, mark read, prune)
--   10. Scheduling: pg_cron jobs when the extension exists, plus
--       run_daily_maintenance() for any other scheduler
--
-- SCHEMA ASSUMPTIONS
-- Checked against social_media_schema.sql. Names below follow it and
-- what NoteNet.sql already uses:
--   * follow(follower_id, followed_id), block(blocker_id, blocked_id),
--     mute(muter_id, muted_id), comment_like(user_id, comment_id)
--   * notification(recipient_user_id, actor_user_id, post_id, comment_id,
--     notification_type)
--   * report(reporter_id, reported_post_id, reported_comment_id, reason,
--     details, status, created_at)
--   * app_user(username, display_name, bio, avatar_url, birthday, role_id,
--     is_private, ...). register_user() inserts those columns plus the
--     email / password_hash columns added here. If your app_user table has
--     OTHER required columns without defaults, add them to register_user().
--   * role: the base schema allows 'admin', 'guardian', 'standard' and
--     'child' but inserts none of them. This file inserts any that are
--     missing. register_user() gives under-18s 'child' and everyone else
--     'standard'. 'guardian' is only ever set with set_user_role().
--   * The existing keyword_match table is NOT touched (its columns were
--     not visible). Keyword filtering uses new tables named
--     moderation_keyword and moderation_keyword_match.
--
-- DESIGN NOTES
--   * Mentions and keyword filtering run from triggers on post and
--     comment, so create_post / update_post / create_comment in
--     NoteNet.sql did not have to change.
--   * "Deactivate" and "delete" account are one soft delete
--     (account_deleted_at) with a 30-day grace period; restore_account()
--     undoes it and purge_deleted_accounts() removes the data afterwards.
--   * To make the first admin, run once by hand:
--       UPDATE app_user SET role_id = (SELECT role_id FROM role WHERE name = 'admin')
--       WHERE username = 'your_username';
--
-- SECURITY
-- Like NoteNet.sql, these functions trust the user IDs they are given.
-- Call them only from your trusted backend after it has authenticated the
-- caller. Hash passwords in the backend (argon2 / bcrypt / PBKDF2); the
-- database only stores and returns the hash. get_user_for_login() returns
-- that hash, so never expose it to the browser.
-- ============================================================

BEGIN;

-- ============================================================
-- Roles. The base schema allows exactly four role names but does not
-- insert them, and nothing works (register_user, is_admin) without them.
-- Existing rows are left alone.
-- ============================================================
INSERT INTO role(name)
SELECT v.name
FROM (VALUES ('standard'), ('child'), ('guardian'), ('admin')) AS v(name)
WHERE NOT EXISTS (SELECT 1 FROM role r WHERE r.name = v.name);

-- ============================================================
-- 0. Helper used while this script runs: widens a CHECK constraint
--    (or enum) so it also allows new values. Needed because the allowed
--    notification types, report reasons, etc. in the base schema are not
--    visible from here.
-- ============================================================

CREATE OR REPLACE FUNCTION notenet_widen_check(
    p_table REGCLASS,
    p_column TEXT,
    p_values TEXT[]
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_kind "char";
    v_type REGTYPE;
    v_con RECORD;
    v_existing TEXT[];
    v_all TEXT[];
    v_val TEXT;
BEGIN
    SELECT t.typtype, a.atttypid::REGTYPE
    INTO v_kind, v_type
    FROM pg_attribute a
    JOIN pg_type t ON t.oid = a.atttypid
    WHERE a.attrelid = p_table AND a.attname = p_column AND NOT a.attisdropped;
    IF NOT FOUND THEN
        RETURN;
    END IF;

    -- Enum column: add the missing labels.
    IF v_kind = 'e' THEN
        FOREACH v_val IN ARRAY p_values LOOP
            EXECUTE format('ALTER TYPE %s ADD VALUE IF NOT EXISTS %L', v_type, v_val);
        END LOOP;
        RETURN;
    END IF;

    -- Text column with a single-column "IN (...)" style CHECK: widen it.
    FOR v_con IN
        SELECT c.conname, pg_get_constraintdef(c.oid) AS def
        FROM pg_constraint c
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        WHERE c.conrelid = p_table
          AND c.contype = 'c'
          AND array_length(c.conkey, 1) = 1
          AND a.attname = p_column
    LOOP
        IF v_con.def !~ '(= ANY|\mIN\M)' THEN
            CONTINUE;
        END IF;
        SELECT COALESCE(array_agg(DISTINCT m[1]), ARRAY[]::TEXT[])
        INTO v_existing
        FROM regexp_matches(v_con.def, '''([^'']*)''', 'g') AS m;
        IF cardinality(v_existing) = 0 OR p_values <@ v_existing THEN
            CONTINUE;
        END IF;
        SELECT array_agg(DISTINCT x ORDER BY x)
        INTO v_all
        FROM unnest(v_existing || p_values) AS x;

        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', p_table, v_con.conname);
        EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I CHECK (%I IN (%s))',
                       p_table, v_con.conname, p_column,
                       (SELECT string_agg(quote_literal(x), ', ') FROM unnest(v_all) AS x));
    END LOOP;
END;
$$;

-- ============================================================
-- 1. Schema extensions
-- ============================================================

-- Accounts: login identifiers. password_hash holds a hash made by the
-- backend (never a plain-text password).
ALTER TABLE app_user
    ADD COLUMN IF NOT EXISTS email VARCHAR(255),
    ADD COLUMN IF NOT EXISTS password_hash TEXT;

DO $$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS uq_app_user_email_lower
        ON app_user (lower(email)) WHERE email IS NOT NULL;
EXCEPTION WHEN unique_violation THEN
    RAISE NOTICE 'Duplicate e-mails already exist (ignoring case); unique e-mail index not created.';
END;
$$;

DO $$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS uq_app_user_username_lower
        ON app_user (lower(username));
EXCEPTION WHEN unique_violation THEN
    RAISE NOTICE 'Usernames that differ only by case already exist; case-insensitive unique index not created.';
END;
$$;

-- The relationship tables are listed in date order by the list functions.
ALTER TABLE follow ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP;
ALTER TABLE block  ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP;
ALTER TABLE mute   ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP;

-- Comments: edit time, and "removed by someone other than the author"
-- (a moderator or the post owner). Only an admin can undo that.
ALTER TABLE comment
    ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS moderation_hidden_at TIMESTAMPTZ;

-- Notifications: read tracking; follow notifications have no post.
ALTER TABLE notification
    ADD COLUMN IF NOT EXISTS read_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP;
ALTER TABLE notification ALTER COLUMN post_id DROP NOT NULL;
ALTER TABLE notification ALTER COLUMN comment_id DROP NOT NULL;

-- Moderation log: automatic actions (keyword filter) have no admin, and
-- account suspensions point at a user instead of a post/comment.
ALTER TABLE moderation_log ALTER COLUMN admin_user_id DROP NOT NULL;
ALTER TABLE moderation_log ADD COLUMN IF NOT EXISTS target_user_id BIGINT;

-- Pending follow requests for private accounts.
CREATE TABLE IF NOT EXISTS follow_request (
    follower_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    followed_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (follower_id, followed_id),
    CHECK (follower_id <> followed_id)
);

-- @mentions.
CREATE TABLE IF NOT EXISTS post_mention (
    post_id BIGINT NOT NULL REFERENCES post(post_id) ON DELETE CASCADE,
    mentioned_user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (post_id, mentioned_user_id)
);

CREATE TABLE IF NOT EXISTS comment_mention (
    comment_id BIGINT NOT NULL REFERENCES comment(comment_id) ON DELETE CASCADE,
    mentioned_user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (comment_id, mentioned_user_id)
);

-- Sticky Notes (bookmarks). "note" is an optional private label.
CREATE TABLE IF NOT EXISTS sticky_note (
    sticky_note_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    post_id BIGINT NOT NULL REFERENCES post(post_id) ON DELETE CASCADE,
    note VARCHAR(280),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_sticky_note_user_post UNIQUE (user_id, post_id)
);

-- Keyword filter: words the admins want flagged (or auto-hidden).
CREATE TABLE IF NOT EXISTS moderation_keyword (
    moderation_keyword_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    keyword VARCHAR(100) NOT NULL,
    action VARCHAR(10) NOT NULL DEFAULT 'flag' CHECK (action IN ('flag','hide')),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_by BIGINT REFERENCES app_user(user_id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_moderation_keyword_lower
    ON moderation_keyword (lower(keyword));

CREATE TABLE IF NOT EXISTS moderation_keyword_match (
    moderation_keyword_match_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    moderation_keyword_id BIGINT NOT NULL
        REFERENCES moderation_keyword(moderation_keyword_id) ON DELETE CASCADE,
    post_id BIGINT REFERENCES post(post_id) ON DELETE CASCADE,
    comment_id BIGINT REFERENCES comment(comment_id) ON DELETE CASCADE,
    status VARCHAR(10) NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','reviewed','dismissed')),
    matched_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK ((post_id IS NULL) <> (comment_id IS NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_kw_match_post
    ON moderation_keyword_match (moderation_keyword_id, post_id) WHERE post_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_kw_match_comment
    ON moderation_keyword_match (moderation_keyword_id, comment_id) WHERE comment_id IS NOT NULL;

-- Allow the new notification types, report reasons and moderation actions
-- in whatever CHECK constraints / enums the base schema defined. A failure
-- here only prints a notice; the rest of the script still runs.
DO $$
BEGIN
    BEGIN
        PERFORM notenet_widen_check('notification', 'notification_type',
            ARRAY['like','comment','repost','follow','follow_request','follow_accept','mention']);
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not extend notification.notification_type: %', SQLERRM;
    END;
    BEGIN
        PERFORM notenet_widen_check('report', 'reason',
            ARRAY['spam','harassment','hate_speech','violence','nudity','self_harm',
                  'misinformation','impersonation','other','moderation']);
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not extend report.reason: %', SQLERRM;
    END;
    BEGIN
        PERFORM notenet_widen_check('report_review', 'action',
            ARRAY['hide','flag','restore','delete','review','dismiss','resolve']);
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not extend report_review.action: %', SQLERRM;
    END;
    BEGIN
        PERFORM notenet_widen_check('moderation_log', 'action',
            ARRAY['hide','delete','flag','restore','review','dismiss','suspend','unsuspend','role']);
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not extend moderation_log.action: %', SQLERRM;
    END;
END;
$$;

-- Indexes for the new routines.
CREATE INDEX IF NOT EXISTS idx_follow_request_followed
    ON follow_request(followed_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_post_mention_user
    ON post_mention(mentioned_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_comment_mention_user
    ON comment_mention(mentioned_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_sticky_note_user
    ON sticky_note(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notification_recipient
    ON notification(recipient_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_follow_followed
    ON follow(followed_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_block_blocked
    ON block(blocked_id);
CREATE INDEX IF NOT EXISTS idx_mute_muted
    ON mute(muted_id);
CREATE INDEX IF NOT EXISTS idx_moderation_keyword_match_status
    ON moderation_keyword_match(status, matched_at DESC);
CREATE INDEX IF NOT EXISTS idx_app_user_deleted
    ON app_user(account_deleted_at) WHERE account_deleted_at IS NOT NULL;

-- Full-text search indexes (skipped when a GIN index on search_vector
-- already exists under another name).
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_indexes
                   WHERE schemaname = current_schema() AND tablename = 'post'
                     AND indexdef ILIKE '%USING gin%' AND indexdef ILIKE '%search_vector%') THEN
        CREATE INDEX idx_post_search_vector ON post USING GIN (search_vector);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_indexes
                   WHERE schemaname = current_schema() AND tablename = 'app_user'
                     AND indexdef ILIKE '%USING gin%' AND indexdef ILIKE '%search_vector%') THEN
        CREATE INDEX idx_app_user_search_vector ON app_user USING GIN (search_vector);
    END IF;
END;
$$;

-- ============================================================
-- 2. Relationships: follow, block, mute
-- ============================================================

CREATE OR REPLACE FUNCTION is_blocked_between(p_a BIGINT, p_b BIGINT)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1 FROM block b
        WHERE (b.blocker_id = p_a AND b.blocked_id = p_b)
           OR (b.blocker_id = p_b AND b.blocked_id = p_a)
    );
$$;

-- Follower / following lists of a private account are visible only to the
-- account owner, its followers, and admins. Blocks hide the lists both ways.
CREATE OR REPLACE FUNCTION can_view_user_lists(
    p_target_user_id BIGINT,
    p_requesting_user_id BIGINT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM app_user t
        WHERE t.user_id = p_target_user_id
          AND t.is_suspended = FALSE
          AND t.account_deleted_at IS NULL
          AND (
                p_requesting_user_id = t.user_id
                OR is_admin(p_requesting_user_id)
                OR (
                    NOT is_blocked_between(t.user_id, p_requesting_user_id)
                    AND (
                        t.is_private = FALSE
                        OR EXISTS (SELECT 1 FROM follow f
                                   WHERE f.follower_id = p_requesting_user_id
                                     AND f.followed_id = t.user_id)
                    )
                )
          )
    );
$$;

-- Returns 'following' or 'requested' (private account waiting for approval),
-- or the state the pair was already in.
CREATE OR REPLACE FUNCTION follow_user(p_follower_id BIGINT, p_followed_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_private BOOLEAN;
BEGIN
    IF p_follower_id = p_followed_id THEN
        RAISE EXCEPTION 'Users cannot follow themselves';
    END IF;
    IF NOT is_active_user(p_follower_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to follow';
    END IF;

    SELECT u.is_private INTO v_private
    FROM app_user u
    WHERE u.user_id = p_followed_id
      AND u.is_suspended = FALSE
      AND u.account_deleted_at IS NULL;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'User does not exist';
    END IF;

    IF is_blocked_between(p_follower_id, p_followed_id) THEN
        RAISE EXCEPTION 'You cannot follow this user';
    END IF;

    IF EXISTS (SELECT 1 FROM follow f
               WHERE f.follower_id = p_follower_id AND f.followed_id = p_followed_id) THEN
        RETURN 'following';
    END IF;
    IF EXISTS (SELECT 1 FROM follow_request fr
               WHERE fr.follower_id = p_follower_id AND fr.followed_id = p_followed_id) THEN
        RETURN 'requested';
    END IF;

    IF COALESCE(v_private, FALSE) THEN
        INSERT INTO follow_request(follower_id, followed_id)
        VALUES (p_follower_id, p_followed_id)
        ON CONFLICT DO NOTHING;

        INSERT INTO notification(recipient_user_id, actor_user_id, notification_type)
        SELECT p_followed_id, p_follower_id, 'follow_request'
        WHERE NOT EXISTS (
            SELECT 1 FROM notification n
            WHERE n.recipient_user_id = p_followed_id
              AND n.actor_user_id = p_follower_id
              AND n.notification_type = 'follow_request'
              AND n.created_at > CURRENT_TIMESTAMP - INTERVAL '1 day');
        RETURN 'requested';
    END IF;

    INSERT INTO follow(follower_id, followed_id)
    VALUES (p_follower_id, p_followed_id)
    ON CONFLICT DO NOTHING;

    INSERT INTO notification(recipient_user_id, actor_user_id, notification_type)
    SELECT p_followed_id, p_follower_id, 'follow'
    WHERE NOT EXISTS (
        SELECT 1 FROM notification n
        WHERE n.recipient_user_id = p_followed_id
          AND n.actor_user_id = p_follower_id
          AND n.notification_type = 'follow'
          AND n.created_at > CURRENT_TIMESTAMP - INTERVAL '1 day');
    RETURN 'following';
END;
$$;

-- Also cancels a pending follow request. TRUE if anything was removed.
CREATE OR REPLACE FUNCTION unfollow_user(p_follower_id BIGINT, p_followed_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_follows INTEGER;
    v_requests INTEGER;
BEGIN
    DELETE FROM follow f
    WHERE f.follower_id = p_follower_id AND f.followed_id = p_followed_id;
    GET DIAGNOSTICS v_follows = ROW_COUNT;

    DELETE FROM follow_request fr
    WHERE fr.follower_id = p_follower_id AND fr.followed_id = p_followed_id;
    GET DIAGNOSTICS v_requests = ROW_COUNT;

    RETURN (v_follows + v_requests) > 0;
END;
$$;

-- The private account's owner accepts or declines a request.
-- Returns FALSE if there was no such pending request (or it could no
-- longer be accepted).
CREATE OR REPLACE FUNCTION respond_follow_request(
    p_followed_id BIGINT,
    p_follower_id BIGINT,
    p_accept BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM follow_request fr
    WHERE fr.followed_id = p_followed_id AND fr.follower_id = p_follower_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF NOT COALESCE(p_accept, FALSE) THEN
        RETURN TRUE;
    END IF;

    IF NOT is_active_user(p_followed_id)
       OR NOT is_active_user(p_follower_id)
       OR is_blocked_between(p_followed_id, p_follower_id) THEN
        RETURN FALSE;
    END IF;

    INSERT INTO follow(follower_id, followed_id)
    VALUES (p_follower_id, p_followed_id)
    ON CONFLICT DO NOTHING;

    INSERT INTO notification(recipient_user_id, actor_user_id, notification_type)
    VALUES (p_follower_id, p_followed_id, 'follow_accept');
    RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION get_follow_requests(
    p_user_id BIGINT,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(user_id BIGINT, username TEXT, display_name TEXT,
              avatar_url TEXT, requested_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT,
           u.avatar_url::TEXT, fr.created_at
    FROM follow_request fr
    JOIN app_user u ON u.user_id = fr.follower_id
    WHERE fr.followed_id = p_user_id
      AND u.is_suspended = FALSE
      AND u.account_deleted_at IS NULL
    ORDER BY fr.created_at DESC, u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

CREATE OR REPLACE FUNCTION get_followers(
    p_user_id BIGINT,
    p_requesting_user_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(user_id BIGINT, username TEXT, display_name TEXT,
              avatar_url TEXT, followed_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF NOT can_view_user_lists(p_user_id, p_requesting_user_id) THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT,
           u.avatar_url::TEXT, f.created_at
    FROM follow f
    JOIN app_user u ON u.user_id = f.follower_id
    WHERE f.followed_id = p_user_id
      AND u.is_suspended = FALSE
      AND u.account_deleted_at IS NULL
      AND (p_requesting_user_id IS NULL
           OR NOT is_blocked_between(p_requesting_user_id, u.user_id))
    ORDER BY f.created_at DESC, u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

CREATE OR REPLACE FUNCTION get_following(
    p_user_id BIGINT,
    p_requesting_user_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(user_id BIGINT, username TEXT, display_name TEXT,
              avatar_url TEXT, followed_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF NOT can_view_user_lists(p_user_id, p_requesting_user_id) THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT,
           u.avatar_url::TEXT, f.created_at
    FROM follow f
    JOIN app_user u ON u.user_id = f.followed_id
    WHERE f.follower_id = p_user_id
      AND u.is_suspended = FALSE
      AND u.account_deleted_at IS NULL
      AND (p_requesting_user_id IS NULL
           OR NOT is_blocked_between(p_requesting_user_id, u.user_id))
    ORDER BY f.created_at DESC, u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Everything the profile page needs to draw the Follow / Block / Mute buttons.
CREATE OR REPLACE FUNCTION get_relationship(p_viewer_id BIGINT, p_target_id BIGINT)
RETURNS TABLE(
    is_following BOOLEAN, is_followed_by BOOLEAN,
    has_requested BOOLEAN, has_incoming_request BOOLEAN,
    is_blocking BOOLEAN, is_blocked_by BOOLEAN, is_muting BOOLEAN
)
LANGUAGE SQL
STABLE
AS $$
    SELECT
        EXISTS (SELECT 1 FROM follow f
                WHERE f.follower_id = p_viewer_id AND f.followed_id = p_target_id),
        EXISTS (SELECT 1 FROM follow f
                WHERE f.follower_id = p_target_id AND f.followed_id = p_viewer_id),
        EXISTS (SELECT 1 FROM follow_request fr
                WHERE fr.follower_id = p_viewer_id AND fr.followed_id = p_target_id),
        EXISTS (SELECT 1 FROM follow_request fr
                WHERE fr.follower_id = p_target_id AND fr.followed_id = p_viewer_id),
        EXISTS (SELECT 1 FROM block b
                WHERE b.blocker_id = p_viewer_id AND b.blocked_id = p_target_id),
        EXISTS (SELECT 1 FROM block b
                WHERE b.blocker_id = p_target_id AND b.blocked_id = p_viewer_id),
        EXISTS (SELECT 1 FROM mute m
                WHERE m.muter_id = p_viewer_id AND m.muted_id = p_target_id);
$$;

-- Blocking removes any follow or pending request in BOTH directions.
-- TRUE if the block is new.
CREATE OR REPLACE FUNCTION block_user(p_blocker_id BIGINT, p_blocked_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_new BOOLEAN;
BEGIN
    IF p_blocker_id = p_blocked_id THEN
        RAISE EXCEPTION 'Users cannot block themselves';
    END IF;
    IF NOT is_active_user(p_blocker_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to block';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM app_user u
                   WHERE u.user_id = p_blocked_id AND u.account_deleted_at IS NULL) THEN
        RAISE EXCEPTION 'User does not exist';
    END IF;

    INSERT INTO block(blocker_id, blocked_id)
    VALUES (p_blocker_id, p_blocked_id)
    ON CONFLICT DO NOTHING;
    v_new := FOUND;

    DELETE FROM follow f
    WHERE (f.follower_id = p_blocker_id AND f.followed_id = p_blocked_id)
       OR (f.follower_id = p_blocked_id AND f.followed_id = p_blocker_id);
    DELETE FROM follow_request fr
    WHERE (fr.follower_id = p_blocker_id AND fr.followed_id = p_blocked_id)
       OR (fr.follower_id = p_blocked_id AND fr.followed_id = p_blocker_id);

    RETURN v_new;
END;
$$;

CREATE OR REPLACE FUNCTION unblock_user(p_blocker_id BIGINT, p_blocked_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM block b
    WHERE b.blocker_id = p_blocker_id AND b.blocked_id = p_blocked_id;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION get_blocked_users(
    p_user_id BIGINT,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(user_id BIGINT, username TEXT, display_name TEXT,
              avatar_url TEXT, blocked_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT,
           u.avatar_url::TEXT, b.created_at
    FROM block b
    JOIN app_user u ON u.user_id = b.blocked_id
    WHERE b.blocker_id = p_user_id
      AND u.account_deleted_at IS NULL
    ORDER BY b.created_at DESC, u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Muting hides a user's posts from the muter's feed (see generate_user_feed)
-- and silences their @mention notifications, without telling them.
CREATE OR REPLACE FUNCTION mute_user(p_muter_id BIGINT, p_muted_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_muter_id = p_muted_id THEN
        RAISE EXCEPTION 'Users cannot mute themselves';
    END IF;
    IF NOT is_active_user(p_muter_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to mute';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM app_user u
                   WHERE u.user_id = p_muted_id AND u.account_deleted_at IS NULL) THEN
        RAISE EXCEPTION 'User does not exist';
    END IF;

    INSERT INTO mute(muter_id, muted_id)
    VALUES (p_muter_id, p_muted_id)
    ON CONFLICT DO NOTHING;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION unmute_user(p_muter_id BIGINT, p_muted_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM mute m
    WHERE m.muter_id = p_muter_id AND m.muted_id = p_muted_id;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION get_muted_users(
    p_user_id BIGINT,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(user_id BIGINT, username TEXT, display_name TEXT,
              avatar_url TEXT, muted_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT,
           u.avatar_url::TEXT, m.created_at
    FROM mute m
    JOIN app_user u ON u.user_id = m.muted_id
    WHERE m.muter_id = p_user_id
      AND u.account_deleted_at IS NULL
    ORDER BY m.created_at DESC, u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- ============================================================
-- 3. Comments: like, unlike, edit, delete, restore
-- ============================================================

-- A comment can be seen when it is not deleted and its post can be seen.
CREATE OR REPLACE FUNCTION can_view_comment(
    p_comment_id BIGINT,
    p_requesting_user_id BIGINT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM comment c
        WHERE c.comment_id = p_comment_id
          AND c.deleted_at IS NULL
          AND can_view_post(c.post_id, p_requesting_user_id)
    );
$$;

CREATE OR REPLACE FUNCTION like_comment(p_comment_id BIGINT, p_user_id BIGINT)
RETURNS TABLE(success BOOLEAN, new_like_count INTEGER)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_owner BIGINT;
    v_post_id BIGINT;
    v_count INTEGER;
    v_inserted BOOLEAN;
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to like comments';
    END IF;
    IF NOT can_view_comment(p_comment_id, p_user_id) THEN
        RAISE EXCEPTION 'Comment does not exist or is not visible to this user';
    END IF;

    SELECT c.user_id, c.post_id INTO v_owner, v_post_id
    FROM comment c WHERE c.comment_id = p_comment_id;

    IF is_blocked_between(p_user_id, v_owner) THEN
        RAISE EXCEPTION 'You cannot interact with this comment';
    END IF;

    INSERT INTO comment_like(user_id, comment_id)
    VALUES (p_user_id, p_comment_id)
    ON CONFLICT DO NOTHING;
    v_inserted := FOUND;

    IF v_inserted AND v_owner <> p_user_id THEN
        INSERT INTO notification(recipient_user_id, actor_user_id, post_id,
                                 comment_id, notification_type)
        SELECT v_owner, p_user_id, v_post_id, p_comment_id, 'like'
        WHERE NOT EXISTS (
            SELECT 1 FROM notification n
            WHERE n.recipient_user_id = v_owner
              AND n.actor_user_id = p_user_id
              AND n.comment_id = p_comment_id
              AND n.notification_type = 'like');
    END IF;

    SELECT c.like_count INTO v_count FROM comment c WHERE c.comment_id = p_comment_id;
    RETURN QUERY SELECT v_inserted, v_count;
END;
$$;

CREATE OR REPLACE FUNCTION unlike_comment(p_comment_id BIGINT, p_user_id BIGINT)
RETURNS TABLE(success BOOLEAN, new_like_count INTEGER)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_deleted INTEGER;
    v_count INTEGER;
BEGIN
    DELETE FROM comment_like cl
    WHERE cl.comment_id = p_comment_id AND cl.user_id = p_user_id;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    SELECT c.like_count INTO v_count FROM comment c WHERE c.comment_id = p_comment_id;
    RETURN QUERY SELECT (v_deleted > 0), COALESCE(v_count, 0);
END;
$$;

CREATE OR REPLACE FUNCTION get_comment_likes(
    p_comment_id BIGINT,
    p_requesting_user_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(user_id BIGINT, username TEXT, display_name TEXT,
              avatar_url TEXT, liked_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF NOT can_view_comment(p_comment_id, p_requesting_user_id) THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT,
           u.avatar_url::TEXT, cl.created_at
    FROM comment_like cl
    JOIN app_user u ON u.user_id = cl.user_id
    WHERE cl.comment_id = p_comment_id
      AND u.is_suspended = FALSE
      AND u.account_deleted_at IS NULL
    ORDER BY cl.created_at DESC, u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Only the author can edit; the same 1-200 character rule as create_comment.
-- Returns FALSE when the text did not change.
CREATE OR REPLACE FUNCTION edit_comment(
    p_comment_id BIGINT,
    p_user_id BIGINT,
    p_new_content TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_comment comment%ROWTYPE;
BEGIN
    IF p_new_content IS NULL OR length(trim(p_new_content)) = 0
       OR length(p_new_content) > 200 THEN
        RAISE EXCEPTION 'Comment must contain 1 to 200 characters';
    END IF;

    SELECT * INTO v_comment
    FROM comment WHERE comment.comment_id = p_comment_id
    FOR UPDATE;
    IF NOT FOUND OR v_comment.deleted_at IS NOT NULL THEN
        RAISE EXCEPTION 'Comment does not exist';
    END IF;
    IF v_comment.user_id <> p_user_id THEN
        RAISE EXCEPTION 'Only the author may edit this comment';
    END IF;
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'Suspended or deleted accounts cannot edit comments';
    END IF;
    IF v_comment.content IS NOT DISTINCT FROM p_new_content THEN
        RETURN FALSE;
    END IF;

    UPDATE comment
    SET content = p_new_content,
        edited_at = CURRENT_TIMESTAMP
    WHERE comment.comment_id = p_comment_id;
    RETURN TRUE;
END;
$$;

-- Soft-deletes a comment (a "[deleted]" placeholder stays while it still
-- has live replies - see get_post_comments). Allowed for the author, the
-- owner of the post, and admins. When someone OTHER than the author deletes
-- it, it is marked moderator-hidden so the author cannot bring it back.
CREATE OR REPLACE FUNCTION delete_comment(p_comment_id BIGINT, p_user_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_comment comment%ROWTYPE;
    v_post_owner BIGINT;
    v_is_author BOOLEAN;
BEGIN
    SELECT * INTO v_comment
    FROM comment WHERE comment.comment_id = p_comment_id
    FOR UPDATE;
    IF NOT FOUND OR v_comment.deleted_at IS NOT NULL THEN
        RETURN FALSE;
    END IF;

    SELECT p.user_id INTO v_post_owner FROM post p WHERE p.post_id = v_comment.post_id;
    v_is_author := (v_comment.user_id = p_user_id);

    IF NOT v_is_author AND v_post_owner IS DISTINCT FROM p_user_id
       AND NOT is_admin(p_user_id) THEN
        RAISE EXCEPTION 'Only the author, the post owner or an admin may delete this comment';
    END IF;

    UPDATE comment
    SET deleted_at = CURRENT_TIMESTAMP,
        moderation_hidden_at = CASE WHEN v_is_author THEN NULL
                                    ELSE CURRENT_TIMESTAMP END
    WHERE comment.comment_id = p_comment_id;

    IF NOT v_is_author AND is_admin(p_user_id) THEN
        INSERT INTO moderation_log(admin_user_id, comment_id, action, reason)
        VALUES (p_user_id, p_comment_id, 'hide', 'Deleted by an admin via delete_comment');
    END IF;
    RETURN TRUE;
END;
$$;

-- The author can restore their own deleted comment unless someone else
-- removed it; admins can restore any comment.
CREATE OR REPLACE FUNCTION restore_comment(p_comment_id BIGINT, p_user_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_comment comment%ROWTYPE;
    v_admin BOOLEAN := is_admin(p_user_id);
BEGIN
    SELECT * INTO v_comment
    FROM comment WHERE comment.comment_id = p_comment_id
    FOR UPDATE;
    IF NOT FOUND OR v_comment.deleted_at IS NULL THEN
        RETURN FALSE;
    END IF;

    IF NOT v_admin THEN
        IF v_comment.user_id <> p_user_id THEN
            RAISE EXCEPTION 'Only the author or an admin may restore this comment';
        END IF;
        IF NOT is_active_user(p_user_id) THEN
            RAISE EXCEPTION 'Suspended or deleted accounts cannot restore comments';
        END IF;
        IF v_comment.moderation_hidden_at IS NOT NULL THEN
            RAISE EXCEPTION 'This comment was removed by someone else; only an admin can restore it';
        END IF;
    END IF;

    UPDATE comment
    SET deleted_at = NULL, moderation_hidden_at = NULL
    WHERE comment.comment_id = p_comment_id;

    IF v_admin AND v_comment.user_id <> p_user_id THEN
        INSERT INTO moderation_log(admin_user_id, comment_id, action, reason)
        VALUES (p_user_id, p_comment_id, 'restore', 'Restored by an admin via restore_comment');
    END IF;
    RETURN TRUE;
END;
$$;

-- ============================================================
-- 4. User accounts
-- ============================================================

-- Names nobody may register (impersonation protection).
CREATE OR REPLACE FUNCTION is_reserved_username(p_username TEXT)
RETURNS BOOLEAN
LANGUAGE SQL
IMMUTABLE
AS $$
    SELECT lower(COALESCE(p_username, '')) = ANY (ARRAY[
        'admin','administrator','moderator','mod','root','support','help',
        'system','staff','notenet','official','null','undefined','anonymous'
    ]);
$$;

-- 3-30 letters, digits or underscores; not reserved; not taken.
CREATE OR REPLACE FUNCTION check_username_available(p_username TEXT)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT COALESCE(trim(p_username) ~ '^[A-Za-z0-9_]{3,30}$', FALSE)
       AND NOT is_reserved_username(trim(p_username))
       AND NOT EXISTS (SELECT 1 FROM app_user u
                       WHERE lower(u.username) = lower(trim(p_username)));
$$;

-- Creates an account. The BACKEND must hash the password first and pass the
-- hash (at least 20 characters, which also catches a plain password sent by
-- mistake). Minimum age is 13; under-18s get the 'child' role, which
-- create_post / update_post already use to keep their posts from going public.
CREATE OR REPLACE FUNCTION register_user(
    p_username TEXT,
    p_email TEXT,
    p_password_hash TEXT,
    p_birthday DATE,
    p_display_name TEXT DEFAULT NULL,
    p_bio TEXT DEFAULT NULL,
    p_avatar_url TEXT DEFAULT NULL
)
RETURNS TABLE(user_id BIGINT, username TEXT, role_name TEXT)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_username TEXT := trim(COALESCE(p_username, ''));
    v_email TEXT := lower(trim(COALESCE(p_email, '')));
    v_display TEXT := NULLIF(trim(COALESCE(p_display_name, '')), '');
    v_bio TEXT := NULLIF(trim(COALESCE(p_bio, '')), '');
    v_avatar TEXT := NULLIF(trim(COALESCE(p_avatar_url, '')), '');
    v_age INTEGER;
    v_role_id BIGINT;
    v_role_name TEXT;
    v_user_id BIGINT;
BEGIN
    IF v_username !~ '^[A-Za-z0-9_]{3,30}$' THEN
        RAISE EXCEPTION 'Username must be 3 to 30 letters, digits or underscores';
    END IF;
    IF is_reserved_username(v_username) THEN
        RAISE EXCEPTION 'That username is reserved';
    END IF;
    IF length(v_email) > 255 OR v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
        RAISE EXCEPTION 'A valid e-mail address is required';
    END IF;
    IF p_password_hash IS NULL OR length(p_password_hash) < 20 THEN
        RAISE EXCEPTION 'A password hash is required (hash the password in the backend first)';
    END IF;
    IF p_birthday IS NULL OR p_birthday > CURRENT_DATE THEN
        RAISE EXCEPTION 'A valid birthday is required';
    END IF;
    v_age := date_part('year', age(CURRENT_DATE, p_birthday))::INTEGER;
    IF v_age < 13 THEN
        RAISE EXCEPTION 'You must be at least 13 years old to register';
    END IF;
    IF v_age > 120 THEN
        RAISE EXCEPTION 'A valid birthday is required';
    END IF;
    IF v_display IS NOT NULL AND length(v_display) > 50 THEN
        RAISE EXCEPTION 'Display name must be 50 characters or fewer';
    END IF;
    IF v_bio IS NOT NULL AND length(v_bio) > 160 THEN
        RAISE EXCEPTION 'Bio must be 160 characters or fewer';
    END IF;
    IF v_avatar IS NOT NULL AND (length(v_avatar) > 2048 OR v_avatar !~ '^(https?://|/)') THEN
        RAISE EXCEPTION 'Avatar must be an http(s) URL or a site path';
    END IF;

    IF EXISTS (SELECT 1 FROM app_user u WHERE lower(u.username) = lower(v_username)) THEN
        RAISE EXCEPTION 'Username is already taken';
    END IF;
    IF EXISTS (SELECT 1 FROM app_user u WHERE lower(u.email) = v_email) THEN
        RAISE EXCEPTION 'E-mail is already registered';
    END IF;

    v_role_id := NULL;
    IF v_age < 18 THEN
        SELECT r.role_id, r.name INTO v_role_id, v_role_name
        FROM role r WHERE r.name = 'child';
    END IF;
    IF v_role_id IS NULL THEN
        SELECT r.role_id, r.name INTO v_role_id, v_role_name
        FROM role r
        WHERE r.name NOT IN ('admin', 'child')
        ORDER BY (r.name = 'standard') DESC,
                 (r.name = 'user') DESC,
                 (r.name IN ('adult', 'member', 'regular')) DESC,
                 r.role_id
        LIMIT 1;
    END IF;
    IF v_role_id IS NULL THEN
        RAISE EXCEPTION 'No ordinary user role exists in the role table';
    END IF;

    BEGIN
        INSERT INTO app_user(username, display_name, email, password_hash,
                             birthday, role_id, bio, avatar_url)
        VALUES (v_username, COALESCE(v_display, v_username), v_email, p_password_hash,
                p_birthday, v_role_id, v_bio, v_avatar)
        RETURNING app_user.user_id INTO v_user_id;
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'Username or e-mail is already in use';
    END;

    RETURN QUERY SELECT v_user_id, v_username, v_role_name;
END;
$$;

-- For the backend's login step: finds the account by username OR e-mail and
-- returns the stored hash so the backend can check the password. Suspended
-- and deleted accounts ARE returned (with their flags) so the backend can
-- show the right message or offer restore_account(). Never expose this to
-- the browser.
CREATE OR REPLACE FUNCTION get_user_for_login(p_identifier TEXT)
RETURNS TABLE(
    user_id BIGINT, username TEXT, email TEXT, password_hash TEXT,
    role_name TEXT, is_suspended BOOLEAN, account_deleted_at TIMESTAMPTZ,
    is_private BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_ident TEXT := lower(trim(COALESCE(p_identifier, '')));
BEGIN
    IF v_ident = '' THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.email::TEXT, u.password_hash::TEXT,
           r.name::TEXT, u.is_suspended, u.account_deleted_at, u.is_private
    FROM app_user u
    JOIN role r ON r.role_id = u.role_id
    WHERE lower(u.username) = v_ident OR lower(u.email) = v_ident
    ORDER BY (lower(u.username) = v_ident) DESC
    LIMIT 1;
END;
$$;

-- Profile page data, looked up by username. Returns no row when the
-- account does not exist, is suspended/deleted (admins can still see
-- suspended ones), or the profile owner has blocked the viewer.
CREATE OR REPLACE FUNCTION get_user_profile(
    p_username TEXT,
    p_requesting_user_id BIGINT DEFAULT NULL
)
RETURNS TABLE(
    user_id BIGINT, username TEXT, display_name TEXT, bio TEXT, avatar_url TEXT,
    is_private BOOLEAN, follower_count BIGINT, following_count BIGINT,
    post_count BIGINT, created_at TIMESTAMPTZ,
    is_self BOOLEAN, can_view_posts BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_admin BOOLEAN := COALESCE(is_admin(p_requesting_user_id), FALSE);
BEGIN
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT, u.bio::TEXT,
           u.avatar_url::TEXT, u.is_private,
           u.follower_count::BIGINT, u.following_count::BIGINT,
           (SELECT count(*) FROM post p
            WHERE p.user_id = u.user_id AND p.status = 'published'
              AND p.deleted_at IS NULL)::BIGINT,
           u.created_at,
           (u.user_id = p_requesting_user_id),
           (v_admin
            OR u.user_id = p_requesting_user_id
            OR (NOT is_blocked_between(u.user_id, p_requesting_user_id)
                AND (u.is_private = FALSE
                     OR EXISTS (SELECT 1 FROM follow f
                                WHERE f.follower_id = p_requesting_user_id
                                  AND f.followed_id = u.user_id))))
    FROM app_user u
    WHERE lower(u.username) = lower(trim(COALESCE(p_username, '')))
      AND u.account_deleted_at IS NULL
      AND (u.is_suspended = FALSE OR v_admin)
      AND (v_admin
           OR NOT EXISTS (SELECT 1 FROM block b
                          WHERE b.blocker_id = u.user_id
                            AND b.blocked_id = p_requesting_user_id));
END;
$$;

-- NULL leaves a field unchanged; an empty string clears bio / avatar.
-- Switching a private account to public accepts all pending requests.
CREATE OR REPLACE FUNCTION update_profile(
    p_user_id BIGINT,
    p_display_name TEXT DEFAULT NULL,
    p_bio TEXT DEFAULT NULL,
    p_avatar_url TEXT DEFAULT NULL,
    p_is_private BOOLEAN DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_display TEXT := trim(p_display_name);
    v_bio TEXT := trim(p_bio);
    v_avatar TEXT := trim(p_avatar_url);
    v_was_private BOOLEAN;
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or cannot be edited';
    END IF;
    IF p_display_name IS NOT NULL AND (length(v_display) = 0 OR length(v_display) > 50) THEN
        RAISE EXCEPTION 'Display name must contain 1 to 50 characters';
    END IF;
    IF v_bio IS NOT NULL AND length(v_bio) > 160 THEN
        RAISE EXCEPTION 'Bio must be 160 characters or fewer';
    END IF;
    IF v_avatar IS NOT NULL AND v_avatar <> ''
       AND (length(v_avatar) > 2048 OR v_avatar !~ '^(https?://|/)') THEN
        RAISE EXCEPTION 'Avatar must be an http(s) URL or a site path';
    END IF;

    SELECT u.is_private INTO v_was_private
    FROM app_user u WHERE u.user_id = p_user_id FOR UPDATE;

    UPDATE app_user u
    SET display_name = CASE WHEN p_display_name IS NULL THEN u.display_name ELSE v_display END,
        bio = CASE WHEN p_bio IS NULL THEN u.bio ELSE NULLIF(v_bio, '') END,
        avatar_url = CASE WHEN p_avatar_url IS NULL THEN u.avatar_url ELSE NULLIF(v_avatar, '') END,
        is_private = COALESCE(p_is_private, u.is_private)
    WHERE u.user_id = p_user_id;

    IF v_was_private AND p_is_private IS NOT NULL AND NOT p_is_private THEN
        INSERT INTO follow(follower_id, followed_id)
        SELECT fr.follower_id, fr.followed_id
        FROM follow_request fr
        WHERE fr.followed_id = p_user_id
          AND is_active_user(fr.follower_id)
          AND NOT is_blocked_between(fr.follower_id, fr.followed_id)
        ON CONFLICT DO NOTHING;
        DELETE FROM follow_request fr WHERE fr.followed_id = p_user_id;
    END IF;
    RETURN TRUE;
END;
$$;

-- The backend checks the OLD password (via get_user_for_login) first.
CREATE OR REPLACE FUNCTION change_password(p_user_id BIGINT, p_new_password_hash TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_new_password_hash IS NULL OR length(p_new_password_hash) < 20 THEN
        RAISE EXCEPTION 'A password hash is required (hash the password in the backend first)';
    END IF;
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or cannot be edited';
    END IF;
    UPDATE app_user SET password_hash = p_new_password_hash WHERE user_id = p_user_id;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION change_email(p_user_id BIGINT, p_new_email TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_email TEXT := lower(trim(COALESCE(p_new_email, '')));
BEGIN
    IF length(v_email) > 255 OR v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
        RAISE EXCEPTION 'A valid e-mail address is required';
    END IF;
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or cannot be edited';
    END IF;
    IF EXISTS (SELECT 1 FROM app_user u
               WHERE lower(u.email) = v_email AND u.user_id <> p_user_id) THEN
        RAISE EXCEPTION 'E-mail is already registered';
    END IF;
    BEGIN
        UPDATE app_user SET email = v_email WHERE user_id = p_user_id;
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'E-mail is already registered';
    END;
    RETURN FOUND;
END;
$$;

-- Deactivate / delete: one soft delete with a grace period. The account,
-- its posts and its profile disappear (can_view_post already hides posts of
-- deleted authors); restore_account() brings everything back until
-- purge_deleted_accounts() removes the data for good.
CREATE OR REPLACE FUNCTION delete_account(p_user_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE app_user
    SET account_deleted_at = CURRENT_TIMESTAMP
    WHERE user_id = p_user_id AND account_deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    DELETE FROM follow_request fr
    WHERE fr.follower_id = p_user_id OR fr.followed_id = p_user_id;
    RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION restore_account(
    p_user_id BIGINT,
    p_grace_days INTEGER DEFAULT 30
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE app_user
    SET account_deleted_at = NULL
    WHERE user_id = p_user_id
      AND account_deleted_at IS NOT NULL
      AND account_deleted_at > CURRENT_TIMESTAMP - make_interval(days => p_grace_days);
    RETURN FOUND;
END;
$$;

-- Permanently removes accounts deleted more than p_grace_days ago. An
-- account that something still references (for example an admin with
-- moderation history) is skipped with a notice instead of failing the run.
CREATE OR REPLACE FUNCTION purge_deleted_accounts(p_grace_days INTEGER DEFAULT 30)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_user RECORD;
    v_count INTEGER := 0;
BEGIN
    FOR v_user IN
        SELECT u.user_id
        FROM app_user u
        WHERE u.account_deleted_at IS NOT NULL
          AND u.account_deleted_at <= CURRENT_TIMESTAMP - make_interval(days => p_grace_days)
        ORDER BY u.user_id
    LOOP
        BEGIN
            DELETE FROM app_user WHERE user_id = v_user.user_id;
            v_count := v_count + 1;
        EXCEPTION WHEN foreign_key_violation THEN
            RAISE NOTICE 'Account % is still referenced and was not purged', v_user.user_id;
        END;
    END LOOP;
    RETURN v_count;
END;
$$;

-- Admin actions on accounts -------------------------------------------------

CREATE OR REPLACE FUNCTION suspend_user(
    p_admin_user_id BIGINT,
    p_target_user_id BIGINT,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_admin_user_id = p_target_user_id THEN
        RAISE EXCEPTION 'Admins cannot suspend themselves';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM app_user u
                   WHERE u.user_id = p_target_user_id AND u.account_deleted_at IS NULL) THEN
        RAISE EXCEPTION 'User does not exist';
    END IF;
    IF is_admin(p_target_user_id) THEN
        RAISE EXCEPTION 'Admin accounts cannot be suspended; change the role first';
    END IF;

    UPDATE app_user
    SET is_suspended = TRUE, suspended_at = CURRENT_TIMESTAMP
    WHERE user_id = p_target_user_id AND is_suspended = FALSE;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    DELETE FROM follow_request fr
    WHERE fr.follower_id = p_target_user_id OR fr.followed_id = p_target_user_id;

    INSERT INTO moderation_log(admin_user_id, target_user_id, action, reason)
    VALUES (p_admin_user_id, p_target_user_id, 'suspend', p_reason);
    RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION unsuspend_user(
    p_admin_user_id BIGINT,
    p_target_user_id BIGINT,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    UPDATE app_user
    SET is_suspended = FALSE, suspended_at = NULL
    WHERE user_id = p_target_user_id AND is_suspended = TRUE;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    INSERT INTO moderation_log(admin_user_id, target_user_id, action, reason)
    VALUES (p_admin_user_id, p_target_user_id, 'unsuspend', p_reason);
    RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION get_suspended_users(
    p_admin_user_id BIGINT,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(user_id BIGINT, username TEXT, display_name TEXT,
              suspended_at TIMESTAMPTZ, last_reason TEXT)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT, u.suspended_at,
           (SELECT ml.reason FROM moderation_log ml
            WHERE ml.target_user_id = u.user_id AND ml.action = 'suspend'
            ORDER BY ml.created_at DESC, ml.moderation_log_id DESC
            LIMIT 1)::TEXT
    FROM app_user u
    WHERE u.is_suspended = TRUE AND u.account_deleted_at IS NULL
    ORDER BY u.suspended_at DESC NULLS LAST, u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Changes someone's role (e.g. promote to 'admin', or move a minor to
-- 'child'). Admins cannot change their own role.
CREATE OR REPLACE FUNCTION set_user_role(
    p_admin_user_id BIGINT,
    p_target_user_id BIGINT,
    p_role_name TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_role_id BIGINT;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_admin_user_id = p_target_user_id THEN
        RAISE EXCEPTION 'Admins cannot change their own role';
    END IF;
    SELECT r.role_id INTO v_role_id FROM role r WHERE r.name = trim(p_role_name);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown role: %', p_role_name;
    END IF;
    UPDATE app_user SET role_id = v_role_id
    WHERE user_id = p_target_user_id
      AND account_deleted_at IS NULL
      AND role_id IS DISTINCT FROM v_role_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    INSERT INTO moderation_log(admin_user_id, target_user_id, action, reason)
    VALUES (p_admin_user_id, p_target_user_id, 'role', 'Role set to ' || trim(p_role_name));
    RETURN TRUE;
END;
$$;

-- ============================================================
-- 5. Search
-- ============================================================

-- Full-text search over published posts the searcher is allowed to see.
-- p_sort is 'relevance' (default) or 'recent'. websearch syntax works:
-- "exact phrase", -excluded, or.
CREATE OR REPLACE FUNCTION search_posts(
    p_query TEXT,
    p_requesting_user_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0,
    p_sort TEXT DEFAULT 'relevance'
)
RETURNS TABLE(
    post_id BIGINT, author_id BIGINT, username TEXT, display_name TEXT,
    avatar_url TEXT, content TEXT, like_count BIGINT, comment_count BIGINT,
    repost_count BIGINT, view_count BIGINT, created_at TIMESTAMPTZ, rank REAL
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_q TEXT := trim(COALESCE(p_query, ''));
    v_sort TEXT := lower(COALESCE(p_sort, 'relevance'));
    v_tsq TSQUERY;
BEGIN
    IF length(v_q) < 1 OR length(v_q) > 200 THEN
        RAISE EXCEPTION 'Search text must contain 1 to 200 characters';
    END IF;
    IF v_sort NOT IN ('relevance', 'recent') THEN
        RAISE EXCEPTION 'Sort must be relevance or recent';
    END IF;
    IF p_limit < 1 OR p_limit > 100 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    v_tsq := websearch_to_tsquery('english', v_q);

    RETURN QUERY
    SELECT p.post_id, p.user_id, u.username::TEXT, u.display_name::TEXT,
           u.avatar_url::TEXT, p.content::TEXT,
           p.like_count::BIGINT, p.comment_count::BIGINT,
           p.repost_count::BIGINT, p.view_count::BIGINT,
           p.created_at, ts_rank(p.search_vector, v_tsq)
    FROM post p
    JOIN app_user u ON u.user_id = p.user_id
    WHERE p.search_vector @@ v_tsq
      AND p.deleted_at IS NULL
      AND p.status = 'published'
      AND can_view_post(p.post_id, p_requesting_user_id)
    ORDER BY (CASE WHEN v_sort = 'relevance' THEN ts_rank(p.search_vector, v_tsq) END) DESC NULLS LAST,
             p.created_at DESC, p.post_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Finds people by username prefix, display name, or bio text. Exact
-- username matches come first. Blocked pairs never see each other; admins
-- can pass p_include_inactive to find suspended accounts too.
CREATE OR REPLACE FUNCTION search_users(
    p_query TEXT,
    p_requesting_user_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0,
    p_include_inactive BOOLEAN DEFAULT FALSE
)
RETURNS TABLE(
    user_id BIGINT, username TEXT, display_name TEXT, bio TEXT,
    avatar_url TEXT, is_private BOOLEAN, follower_count BIGINT,
    is_following BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_q TEXT := lower(regexp_replace(trim(COALESCE(p_query, '')), '^@+', ''));
    v_like TEXT;
    v_tsq TSQUERY;
    v_inactive_ok BOOLEAN := COALESCE(p_include_inactive, FALSE)
                             AND COALESCE(is_admin(p_requesting_user_id), FALSE);
BEGIN
    IF length(v_q) < 1 OR length(v_q) > 100 THEN
        RAISE EXCEPTION 'Search text must contain 1 to 100 characters';
    END IF;
    IF p_limit < 1 OR p_limit > 100 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    -- Escape LIKE wildcards typed by the user.
    v_like := replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_');
    v_tsq := websearch_to_tsquery('english', v_q);

    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT, u.bio::TEXT,
           u.avatar_url::TEXT, u.is_private, u.follower_count::BIGINT,
           EXISTS (SELECT 1 FROM follow f
                   WHERE f.follower_id = p_requesting_user_id
                     AND f.followed_id = u.user_id)
    FROM app_user u
    WHERE (lower(u.username) LIKE v_like || '%' ESCAPE '\'
           OR lower(u.display_name) LIKE '%' || v_like || '%' ESCAPE '\'
           OR u.search_vector @@ v_tsq)
      AND u.account_deleted_at IS NULL
      AND (u.is_suspended = FALSE OR v_inactive_ok)
      AND (p_requesting_user_id IS NULL
           OR NOT is_blocked_between(p_requesting_user_id, u.user_id))
    ORDER BY (lower(u.username) = v_q) DESC,
             (lower(u.username) LIKE v_like || '%' ESCAPE '\') DESC,
             ts_rank(u.search_vector, v_tsq) DESC,
             u.follower_count DESC,
             u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Hashtag autocomplete / search: prefix match, most-used first.
CREATE OR REPLACE FUNCTION search_hashtags(
    p_query TEXT,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(hashtag_id BIGINT, tag_name TEXT, post_count BIGINT)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_q TEXT := lower(regexp_replace(trim(COALESCE(p_query, '')), '^#+', ''));
    v_like TEXT;
BEGIN
    IF length(v_q) < 1 OR length(v_q) > 40 THEN
        RAISE EXCEPTION 'Search text must contain 1 to 40 characters';
    END IF;
    IF p_limit < 1 OR p_limit > 100 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    v_like := replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_');

    RETURN QUERY
    SELECT h.hashtag_id, h.tag_name::TEXT, h.post_count::BIGINT
    FROM hashtag h
    WHERE lower(h.tag_name) LIKE v_like || '%' ESCAPE '\'
      AND h.post_count > 0
    ORDER BY (lower(h.tag_name) = v_q) DESC, h.post_count DESC, h.tag_name
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- ============================================================
-- 6. Reports and moderation (posts AND comments)
-- ============================================================

-- Shared by report_post / report_comment. One report per user per item
-- (a repeat returns the existing report with is_new = FALSE), at most 20
-- new reports per user per hour.
CREATE OR REPLACE FUNCTION create_user_report(
    p_reporter_id BIGINT,
    p_post_id BIGINT,
    p_comment_id BIGINT,
    p_reason TEXT,
    p_details TEXT
)
RETURNS TABLE(report_id BIGINT, is_new BOOLEAN)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_reason TEXT := lower(regexp_replace(trim(COALESCE(p_reason, 'other')), '[[:space:]-]+', '_', 'g'));
    v_details TEXT := NULLIF(trim(COALESCE(p_details, '')), '');
    v_existing BIGINT;
    v_new_id BIGINT;
    v_recent INTEGER;
BEGIN
    IF v_reason NOT IN ('spam','harassment','hate_speech','violence','nudity',
                        'self_harm','misinformation','impersonation','other') THEN
        v_reason := 'other';
    END IF;
    IF v_details IS NOT NULL AND length(v_details) > 1000 THEN
        RAISE EXCEPTION 'Report details must be 1000 characters or fewer';
    END IF;

    SELECT r.report_id INTO v_existing
    FROM report r
    WHERE r.reporter_id = p_reporter_id
      AND r.reported_post_id IS NOT DISTINCT FROM p_post_id
      AND r.reported_comment_id IS NOT DISTINCT FROM p_comment_id
    ORDER BY r.report_id
    LIMIT 1;
    IF FOUND THEN
        RETURN QUERY SELECT v_existing, FALSE;
        RETURN;
    END IF;

    SELECT count(*) INTO v_recent
    FROM report r
    WHERE r.reporter_id = p_reporter_id
      AND r.created_at > CURRENT_TIMESTAMP - INTERVAL '1 hour';
    IF v_recent >= 20 THEN
        RAISE EXCEPTION 'Too many reports in the last hour; please try again later';
    END IF;

    -- The reason is written as a quoted literal so it works whether
    -- report.reason is text or an enum type.
    BEGIN
        EXECUTE format(
            'INSERT INTO report(reporter_id, reported_post_id, reported_comment_id, '
            || 'reason, details, status) VALUES ($1, $2, $3, %L, $4, ''pending'') '
            || 'RETURNING report_id', v_reason)
        INTO v_new_id
        USING p_reporter_id, p_post_id, p_comment_id, v_details;
    EXCEPTION WHEN check_violation OR invalid_text_representation OR datatype_mismatch THEN
        -- The schema did not accept this reason value; fall back to 'other'.
        EXECUTE format(
            'INSERT INTO report(reporter_id, reported_post_id, reported_comment_id, '
            || 'reason, details, status) VALUES ($1, $2, $3, %L, $4, ''pending'') '
            || 'RETURNING report_id', 'other')
        INTO v_new_id
        USING p_reporter_id, p_post_id, p_comment_id, v_details;
    END;

    RETURN QUERY SELECT v_new_id, TRUE;
END;
$$;

-- Reasons: spam, harassment, hate_speech, violence, nudity, self_harm,
-- misinformation, impersonation, other (anything else is stored as 'other').
CREATE OR REPLACE FUNCTION report_post(
    p_reporter_id BIGINT,
    p_post_id BIGINT,
    p_reason TEXT,
    p_details TEXT DEFAULT NULL
)
RETURNS TABLE(report_id BIGINT, is_new BOOLEAN)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_active_user(p_reporter_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to report';
    END IF;
    IF NOT can_view_post(p_post_id, p_reporter_id) THEN
        RAISE EXCEPTION 'Post does not exist or is not visible to this user';
    END IF;
    IF EXISTS (SELECT 1 FROM post p
               WHERE p.post_id = p_post_id AND p.user_id = p_reporter_id) THEN
        RAISE EXCEPTION 'You cannot report your own post';
    END IF;
    RETURN QUERY SELECT * FROM create_user_report(p_reporter_id, p_post_id, NULL, p_reason, p_details);
END;
$$;

CREATE OR REPLACE FUNCTION report_comment(
    p_reporter_id BIGINT,
    p_comment_id BIGINT,
    p_reason TEXT,
    p_details TEXT DEFAULT NULL
)
RETURNS TABLE(report_id BIGINT, is_new BOOLEAN)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_active_user(p_reporter_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to report';
    END IF;
    IF NOT can_view_comment(p_comment_id, p_reporter_id) THEN
        RAISE EXCEPTION 'Comment does not exist or is not visible to this user';
    END IF;
    IF EXISTS (SELECT 1 FROM comment c
               WHERE c.comment_id = p_comment_id AND c.user_id = p_reporter_id) THEN
        RAISE EXCEPTION 'You cannot report your own comment';
    END IF;
    RETURN QUERY SELECT * FROM create_user_report(p_reporter_id, NULL, p_comment_id, p_reason, p_details);
END;
$$;

-- Moves one report to 'reviewing', 'dismissed' or 'acted' and records the
-- decision in report_review. (Hiding or deleting the content with
-- moderate_post / moderate_comment closes its open reports as 'acted' by
-- itself.)
CREATE OR REPLACE FUNCTION review_report(
    p_admin_user_id BIGINT,
    p_report_id BIGINT,
    p_decision TEXT,
    p_notes TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_decision TEXT := lower(trim(COALESCE(p_decision, '')));
    v_status TEXT;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF v_decision NOT IN ('reviewing', 'dismissed', 'acted') THEN
        RAISE EXCEPTION 'Decision must be reviewing, dismissed or acted';
    END IF;

    SELECT r.status INTO v_status FROM report r WHERE r.report_id = p_report_id FOR UPDATE;
    IF NOT FOUND OR v_status = v_decision THEN
        RETURN FALSE;
    END IF;

    -- Values go in as quoted literals so this works whether the columns are
    -- text or enum types.
    EXECUTE format('UPDATE report SET status = %L WHERE report_id = $1', v_decision)
    USING p_report_id;
    EXECUTE format('INSERT INTO report_review(report_id, admin_user_id, action, notes) '
                   || 'VALUES ($1, $2, %L, $3)',
                   CASE v_decision WHEN 'reviewing' THEN 'review'
                                   WHEN 'dismissed' THEN 'dismiss'
                                   ELSE 'resolve' END)
    USING p_report_id, p_admin_user_id, p_notes;
    RETURN TRUE;
END;
$$;

-- Dismisses every open report on one post OR one comment (give exactly one
-- of the two ids). Returns how many reports were closed.
CREATE OR REPLACE FUNCTION dismiss_reports(
    p_admin_user_id BIGINT,
    p_post_id BIGINT DEFAULT NULL,
    p_comment_id BIGINT DEFAULT NULL,
    p_notes TEXT DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF (p_post_id IS NULL) = (p_comment_id IS NULL) THEN
        RAISE EXCEPTION 'Give exactly one of p_post_id or p_comment_id';
    END IF;

    WITH closed AS (
        UPDATE report
        SET status = 'dismissed'
        WHERE status IN ('pending', 'reviewing')
          AND (reported_post_id = p_post_id OR reported_comment_id = p_comment_id)
        RETURNING report_id
    ), logged AS (
        INSERT INTO report_review(report_id, admin_user_id, action, notes)
        SELECT c.report_id, p_admin_user_id, 'dismiss', p_notes FROM closed c
        RETURNING 1
    )
    SELECT count(*) INTO v_count FROM logged;

    IF v_count > 0 THEN
        INSERT INTO moderation_log(admin_user_id, post_id, comment_id, action, reason)
        VALUES (p_admin_user_id, p_post_id, p_comment_id, 'dismiss', p_notes);
    END IF;
    RETURN v_count;
END;
$$;

-- Same actions as moderate_post, for comments:
--   hide    : soft-deletes the comment AND marks it moderator-hidden (only
--             an admin can restore it); closes its open reports as 'acted'
--   delete  : hard-deletes it (the audit entry survives); fails if the
--             comment has replies - use hide for those
--   flag    : opens a moderation report on the comment
--   restore : un-hides / restores the comment
CREATE OR REPLACE FUNCTION moderate_comment(
    p_comment_id BIGINT,
    p_admin_user_id BIGINT,
    p_action TEXT,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_action TEXT;
    v_report_id BIGINT;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;

    v_action := lower(trim(COALESCE(p_action, '')));
    IF v_action NOT IN ('hide', 'delete', 'flag', 'restore') THEN
        RAISE EXCEPTION 'Unsupported moderation action';
    END IF;

    PERFORM 1 FROM comment WHERE comment.comment_id = p_comment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF v_action = 'delete' THEN
        INSERT INTO moderation_log(admin_user_id, comment_id, action, reason)
        VALUES (p_admin_user_id, p_comment_id, v_action, p_reason);
        BEGIN
            DELETE FROM comment WHERE comment.comment_id = p_comment_id;
        EXCEPTION WHEN foreign_key_violation THEN
            RAISE EXCEPTION 'This comment has replies and cannot be hard-deleted; use the hide action';
        END;
        RETURN TRUE;
    END IF;

    IF v_action = 'hide' THEN
        UPDATE comment
        SET deleted_at = COALESCE(deleted_at, CURRENT_TIMESTAMP),
            moderation_hidden_at = CURRENT_TIMESTAMP
        WHERE comment.comment_id = p_comment_id;

        WITH resolved AS (
            UPDATE report
            SET status = 'acted'
            WHERE report.reported_comment_id = p_comment_id
              AND report.status IN ('pending', 'reviewing')
            RETURNING report.report_id
        )
        INSERT INTO report_review(report_id, admin_user_id, action, notes)
        SELECT rs.report_id, p_admin_user_id, 'hide', p_reason
        FROM resolved rs;

    ELSIF v_action = 'flag' THEN
        INSERT INTO report(reporter_id, reported_comment_id, reason, details, status)
        VALUES (p_admin_user_id, p_comment_id, 'moderation', p_reason, 'pending')
        RETURNING report.report_id INTO v_report_id;

        INSERT INTO report_review(report_id, admin_user_id, action, notes)
        VALUES (v_report_id, p_admin_user_id, 'flag', p_reason);

    ELSIF v_action = 'restore' THEN
        UPDATE comment
        SET deleted_at = NULL, moderation_hidden_at = NULL
        WHERE comment.comment_id = p_comment_id;

        INSERT INTO report_review(report_id, admin_user_id, action, notes)
        SELECT r.report_id, p_admin_user_id, 'restore', p_reason
        FROM report r
        WHERE r.reported_comment_id = p_comment_id
        ORDER BY r.created_at DESC
        LIMIT 1;
    END IF;

    INSERT INTO moderation_log(admin_user_id, comment_id, action, reason)
    VALUES (p_admin_user_id, p_comment_id, v_action, p_reason);
    RETURN TRUE;
END;
$$;

-- Mirrors get_flagged_posts. Hidden comments stay listed (admins need them
-- under "actioned" for the audit trail).
CREATE OR REPLACE FUNCTION get_flagged_comments(
    p_admin_user_id BIGINT,
    p_status TEXT DEFAULT 'pending',
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    comment_id BIGINT, post_id BIGINT, author_id BIGINT, content TEXT,
    flag_count BIGINT, flag_reasons TEXT[], flagged_at TIMESTAMPTZ, status TEXT
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_status TEXT := lower(COALESCE(p_status, 'pending'));
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF v_status NOT IN ('pending','reviewed','actioned','dismissed','all') THEN
        RAISE EXCEPTION 'Invalid moderation status';
    END IF;
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT c.comment_id, c.post_id, c.user_id, c.content::TEXT,
           count(r.report_id)::BIGINT,
           COALESCE(array_agg(DISTINCT r.reason::TEXT) FILTER (WHERE r.report_id IS NOT NULL),
                    ARRAY[]::TEXT[]),
           min(r.created_at),
           (CASE
              WHEN bool_or(r.status = 'acted') THEN 'actioned'
              WHEN bool_or(r.status = 'reviewing') THEN 'reviewed'
              WHEN bool_or(r.status = 'pending') THEN 'pending'
              ELSE 'dismissed'
            END)::TEXT
    FROM comment c
    JOIN report r ON r.reported_comment_id = c.comment_id
    WHERE (v_status = 'all'
           OR (v_status = 'pending'   AND r.status = 'pending')
           OR (v_status = 'reviewed'  AND r.status = 'reviewing')
           OR (v_status = 'actioned'  AND r.status = 'acted')
           OR (v_status = 'dismissed' AND r.status = 'dismissed'))
    GROUP BY c.comment_id, c.post_id, c.user_id, c.content
    ORDER BY count(r.report_id) DESC, min(r.created_at), c.comment_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

CREATE OR REPLACE FUNCTION get_comment_report_count(p_comment_id BIGINT)
RETURNS BIGINT
LANGUAGE SQL
STABLE
AS $$
    SELECT count(*)::BIGINT FROM report r WHERE r.reported_comment_id = p_comment_id;
$$;

-- ONE moderation queue for the admin screen: user reports and keyword hits,
-- posts and comments together, one row per flagged item.
--   p_status: 'open' (default), 'closed' or 'all'
CREATE OR REPLACE FUNCTION get_moderation_queue(
    p_admin_user_id BIGINT,
    p_status TEXT DEFAULT 'open',
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    item_type TEXT, item_id BIGINT, post_id BIGINT, author_id BIGINT,
    author_username TEXT, content TEXT, is_hidden BOOLEAN,
    flag_count BIGINT, reasons TEXT[], sources TEXT[],
    first_flagged_at TIMESTAMPTZ, is_open BOOLEAN
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_status TEXT := lower(COALESCE(p_status, 'open'));
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF v_status NOT IN ('open', 'closed', 'all') THEN
        RAISE EXCEPTION 'Status must be open, closed or all';
    END IF;
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;

    RETURN QUERY
    WITH flags AS (
        SELECT 'post'::TEXT AS item_type, r.reported_post_id AS item_id,
               'report'::TEXT AS source, r.reason::TEXT AS reason,
               r.created_at AS flagged_at,
               (r.status IN ('pending', 'reviewing')) AS is_open
        FROM report r WHERE r.reported_post_id IS NOT NULL
        UNION ALL
        SELECT 'comment', r.reported_comment_id, 'report', r.reason::TEXT,
               r.created_at, (r.status IN ('pending', 'reviewing'))
        FROM report r WHERE r.reported_comment_id IS NOT NULL
        UNION ALL
        SELECT 'post', m.post_id, 'keyword', 'keyword: ' || k.keyword::TEXT,
               m.matched_at, (m.status = 'pending')
        FROM moderation_keyword_match m
        JOIN moderation_keyword k ON k.moderation_keyword_id = m.moderation_keyword_id
        WHERE m.post_id IS NOT NULL
        UNION ALL
        SELECT 'comment', m.comment_id, 'keyword', 'keyword: ' || k.keyword::TEXT,
               m.matched_at, (m.status = 'pending')
        FROM moderation_keyword_match m
        JOIN moderation_keyword k ON k.moderation_keyword_id = m.moderation_keyword_id
        WHERE m.comment_id IS NOT NULL
    ), grouped AS (
        SELECT f.item_type, f.item_id,
               count(*)::BIGINT AS flag_count,
               array_agg(DISTINCT f.reason ORDER BY f.reason) AS reasons,
               array_agg(DISTINCT f.source ORDER BY f.source) AS sources,
               min(f.flagged_at) AS first_flagged_at,
               bool_or(f.is_open) AS is_open
        FROM flags f
        GROUP BY f.item_type, f.item_id
    )
    SELECT g.item_type, g.item_id,
           COALESCE(p.post_id, c.post_id),
           COALESCE(p.user_id, c.user_id),
           u.username::TEXT,
           COALESCE(p.content, c.content)::TEXT,
           (COALESCE(p.deleted_at, c.deleted_at) IS NOT NULL),
           g.flag_count, g.reasons, g.sources, g.first_flagged_at, g.is_open
    FROM grouped g
    LEFT JOIN post p ON g.item_type = 'post' AND p.post_id = g.item_id
    LEFT JOIN comment c ON g.item_type = 'comment' AND c.comment_id = g.item_id
    LEFT JOIN app_user u ON u.user_id = COALESCE(p.user_id, c.user_id)
    WHERE (p.post_id IS NOT NULL OR c.comment_id IS NOT NULL)
      AND (v_status = 'all'
           OR (v_status = 'open' AND g.is_open)
           OR (v_status = 'closed' AND NOT g.is_open))
    ORDER BY g.is_open DESC, g.flag_count DESC, g.first_flagged_at, g.item_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Audit trail of every moderation action. All filters are optional.
CREATE OR REPLACE FUNCTION get_moderation_log(
    p_admin_user_id BIGINT,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0,
    p_post_id BIGINT DEFAULT NULL,
    p_comment_id BIGINT DEFAULT NULL,
    p_target_user_id BIGINT DEFAULT NULL
)
RETURNS TABLE(
    moderation_log_id BIGINT, admin_user_id BIGINT, admin_username TEXT,
    action TEXT, post_id BIGINT, comment_id BIGINT, target_user_id BIGINT,
    reason TEXT, created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT ml.moderation_log_id, ml.admin_user_id, u.username::TEXT,
           ml.action::TEXT, ml.post_id, ml.comment_id, ml.target_user_id,
           ml.reason, ml.created_at
    FROM moderation_log ml
    LEFT JOIN app_user u ON u.user_id = ml.admin_user_id
    WHERE (p_post_id IS NULL OR ml.post_id = p_post_id)
      AND (p_comment_id IS NULL OR ml.comment_id = p_comment_id)
      AND (p_target_user_id IS NULL OR ml.target_user_id = p_target_user_id)
    ORDER BY ml.created_at DESC, ml.moderation_log_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- ============================================================
-- 7. Keyword filtering
-- ============================================================
-- Admins keep a list of words. Whenever a post is published or a comment is
-- written / edited, it is checked against the ACTIVE words (whole words,
-- ignoring case). A hit is recorded in moderation_keyword_match and shows
-- up in get_moderation_queue(). A word set to 'hide' also takes the content
-- down at once (moderator-hidden, so only an admin can restore it). Posts
-- and comments by admins are never filtered.

CREATE OR REPLACE FUNCTION regex_escape_text(p_text TEXT)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
AS $$
    SELECT regexp_replace(p_text, '([\\.\[\]\^\$\*\+\?\(\)\{\}\|\-])', '\\\1', 'g');
$$;

-- Whole-word, case-insensitive. Words may contain spaces or symbols; a
-- space in the keyword matches any run of spaces/tabs/newlines, so extra
-- spacing does not dodge the filter.
CREATE OR REPLACE FUNCTION text_matches_keyword(p_text TEXT, p_keyword TEXT)
RETURNS BOOLEAN
LANGUAGE SQL
IMMUTABLE
AS $$
    SELECT COALESCE(
        p_text ~* ('(^|[^[:alnum:]_])'
                   || regexp_replace(regex_escape_text(trim(p_keyword)),
                                     '[[:space:]]+', '[[:space:]]+', 'g')
                   || '($|[^[:alnum:]_])'),
        FALSE);
$$;

-- Lets the front end warn a user before they post. Returns the active
-- words found in the text.
CREATE OR REPLACE FUNCTION check_text_for_keywords(p_text TEXT)
RETURNS TABLE(moderation_keyword_id BIGINT, keyword TEXT, action TEXT)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT k.moderation_keyword_id, k.keyword::TEXT, k.action::TEXT
    FROM moderation_keyword k
    WHERE k.is_active AND text_matches_keyword(p_text, k.keyword)
    ORDER BY k.moderation_keyword_id;
END;
$$;

-- Adds a word (or re-activates / changes an existing one). Returns its id.
CREATE OR REPLACE FUNCTION add_moderation_keyword(
    p_admin_user_id BIGINT,
    p_keyword TEXT,
    p_action TEXT DEFAULT 'flag'
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_keyword TEXT := trim(COALESCE(p_keyword, ''));
    v_action TEXT := lower(trim(COALESCE(p_action, 'flag')));
    v_id BIGINT;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF length(v_keyword) < 2 OR length(v_keyword) > 100 THEN
        RAISE EXCEPTION 'Keyword must contain 2 to 100 characters';
    END IF;
    IF v_action NOT IN ('flag', 'hide') THEN
        RAISE EXCEPTION 'Action must be flag or hide';
    END IF;

    SELECT k.moderation_keyword_id INTO v_id
    FROM moderation_keyword k WHERE lower(k.keyword) = lower(v_keyword);
    IF FOUND THEN
        UPDATE moderation_keyword
        SET is_active = TRUE, action = v_action
        WHERE moderation_keyword_id = v_id;
    ELSE
        INSERT INTO moderation_keyword(keyword, action, created_by)
        VALUES (v_keyword, v_action, p_admin_user_id)
        RETURNING moderation_keyword.moderation_keyword_id INTO v_id;
    END IF;
    RETURN v_id;
END;
$$;

-- Turns a word off (its past matches are kept for the record).
CREATE OR REPLACE FUNCTION deactivate_moderation_keyword(
    p_admin_user_id BIGINT,
    p_keyword_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    UPDATE moderation_keyword SET is_active = FALSE
    WHERE moderation_keyword_id = p_keyword_id AND is_active = TRUE;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION get_moderation_keywords(
    p_admin_user_id BIGINT,
    p_include_inactive BOOLEAN DEFAULT FALSE
)
RETURNS TABLE(moderation_keyword_id BIGINT, keyword TEXT, action TEXT,
              is_active BOOLEAN, match_count BIGINT, created_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    RETURN QUERY
    SELECT k.moderation_keyword_id, k.keyword::TEXT, k.action::TEXT, k.is_active,
           (SELECT count(*) FROM moderation_keyword_match m
            WHERE m.moderation_keyword_id = k.moderation_keyword_id)::BIGINT,
           k.created_at
    FROM moderation_keyword k
    WHERE k.is_active OR COALESCE(p_include_inactive, FALSE)
    ORDER BY lower(k.keyword);
END;
$$;

-- Checks one published post. Returns the number of NEW matches. Existing
-- matches are not re-recorded and never re-hide content, so an admin who
-- restores a post is not overruled the next moment.
CREATE OR REPLACE FUNCTION apply_keyword_filter_post(
    p_post_id BIGINT,
    p_only_keyword_id BIGINT DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_post RECORD;
    v_kw RECORD;
    v_new INTEGER := 0;
    v_hide_reason TEXT;
BEGIN
    SELECT p.post_id, p.user_id, p.content INTO v_post
    FROM post p
    WHERE p.post_id = p_post_id AND p.status = 'published' AND p.deleted_at IS NULL;
    IF NOT FOUND OR is_admin(v_post.user_id) THEN
        RETURN 0;
    END IF;

    FOR v_kw IN
        SELECT k.moderation_keyword_id, k.keyword, k.action
        FROM moderation_keyword k
        WHERE k.is_active
          AND (p_only_keyword_id IS NULL OR k.moderation_keyword_id = p_only_keyword_id)
          AND text_matches_keyword(v_post.content, k.keyword)
        ORDER BY k.moderation_keyword_id
    LOOP
        INSERT INTO moderation_keyword_match(moderation_keyword_id, post_id)
        VALUES (v_kw.moderation_keyword_id, p_post_id)
        ON CONFLICT DO NOTHING;
        IF FOUND THEN
            v_new := v_new + 1;
            IF v_kw.action = 'hide' AND v_hide_reason IS NULL THEN
                v_hide_reason := 'Keyword filter: ' || v_kw.keyword;
            END IF;
        END IF;
    END LOOP;

    IF v_hide_reason IS NOT NULL THEN
        UPDATE post
        SET deleted_at = COALESCE(deleted_at, CURRENT_TIMESTAMP),
            moderation_hidden_at = CURRENT_TIMESTAMP,
            updated_at = CURRENT_TIMESTAMP
        WHERE post.post_id = p_post_id;
        INSERT INTO moderation_log(admin_user_id, post_id, action, reason)
        VALUES (NULL, p_post_id, 'hide', v_hide_reason);
    END IF;
    RETURN v_new;
END;
$$;

CREATE OR REPLACE FUNCTION apply_keyword_filter_comment(
    p_comment_id BIGINT,
    p_only_keyword_id BIGINT DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_comment RECORD;
    v_kw RECORD;
    v_new INTEGER := 0;
    v_hide_reason TEXT;
BEGIN
    SELECT c.comment_id, c.user_id, c.content INTO v_comment
    FROM comment c
    WHERE c.comment_id = p_comment_id AND c.deleted_at IS NULL;
    IF NOT FOUND OR is_admin(v_comment.user_id) THEN
        RETURN 0;
    END IF;

    FOR v_kw IN
        SELECT k.moderation_keyword_id, k.keyword, k.action
        FROM moderation_keyword k
        WHERE k.is_active
          AND (p_only_keyword_id IS NULL OR k.moderation_keyword_id = p_only_keyword_id)
          AND text_matches_keyword(v_comment.content, k.keyword)
        ORDER BY k.moderation_keyword_id
    LOOP
        INSERT INTO moderation_keyword_match(moderation_keyword_id, comment_id)
        VALUES (v_kw.moderation_keyword_id, p_comment_id)
        ON CONFLICT DO NOTHING;
        IF FOUND THEN
            v_new := v_new + 1;
            IF v_kw.action = 'hide' AND v_hide_reason IS NULL THEN
                v_hide_reason := 'Keyword filter: ' || v_kw.keyword;
            END IF;
        END IF;
    END LOOP;

    IF v_hide_reason IS NOT NULL THEN
        UPDATE comment
        SET deleted_at = COALESCE(deleted_at, CURRENT_TIMESTAMP),
            moderation_hidden_at = CURRENT_TIMESTAMP
        WHERE comment.comment_id = p_comment_id;
        INSERT INTO moderation_log(admin_user_id, comment_id, action, reason)
        VALUES (NULL, p_comment_id, 'hide', v_hide_reason);
    END IF;
    RETURN v_new;
END;
$$;

-- A new word only affects new or edited content. This applies one word to
-- everything already published. Returns the number of new matches.
CREATE OR REPLACE FUNCTION rescan_content_for_keyword(
    p_admin_user_id BIGINT,
    p_keyword_id BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_keyword TEXT;
    v_total INTEGER := 0;
    v_id BIGINT;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    SELECT k.keyword INTO v_keyword
    FROM moderation_keyword k WHERE k.moderation_keyword_id = p_keyword_id AND k.is_active;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Keyword does not exist or is not active';
    END IF;

    FOR v_id IN
        SELECT p.post_id FROM post p
        WHERE p.status = 'published' AND p.deleted_at IS NULL
          AND text_matches_keyword(p.content, v_keyword)
        ORDER BY p.post_id
    LOOP
        v_total := v_total + apply_keyword_filter_post(v_id, p_keyword_id);
    END LOOP;
    FOR v_id IN
        SELECT c.comment_id FROM comment c
        WHERE c.deleted_at IS NULL
          AND text_matches_keyword(c.content, v_keyword)
        ORDER BY c.comment_id
    LOOP
        v_total := v_total + apply_keyword_filter_comment(v_id, p_keyword_id);
    END LOOP;
    RETURN v_total;
END;
$$;

-- Keyword hits waiting for an admin (or already handled).
CREATE OR REPLACE FUNCTION get_keyword_matches(
    p_admin_user_id BIGINT,
    p_status TEXT DEFAULT 'pending',
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    moderation_keyword_match_id BIGINT, keyword TEXT, keyword_action TEXT,
    item_type TEXT, post_id BIGINT, comment_id BIGINT, author_id BIGINT,
    content TEXT, is_hidden BOOLEAN, status TEXT, matched_at TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_status TEXT := lower(COALESCE(p_status, 'pending'));
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF v_status NOT IN ('pending', 'reviewed', 'dismissed', 'all') THEN
        RAISE EXCEPTION 'Status must be pending, reviewed, dismissed or all';
    END IF;
    IF p_limit < 1 OR p_limit > 500 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT m.moderation_keyword_match_id, k.keyword::TEXT, k.action::TEXT,
           (CASE WHEN m.post_id IS NOT NULL THEN 'post' ELSE 'comment' END)::TEXT,
           COALESCE(m.post_id, c.post_id), m.comment_id,
           COALESCE(p.user_id, c.user_id),
           COALESCE(p.content, c.content)::TEXT,
           (COALESCE(p.deleted_at, c.deleted_at) IS NOT NULL),
           m.status::TEXT, m.matched_at
    FROM moderation_keyword_match m
    JOIN moderation_keyword k ON k.moderation_keyword_id = m.moderation_keyword_id
    LEFT JOIN post p ON p.post_id = m.post_id
    LEFT JOIN comment c ON c.comment_id = m.comment_id
    WHERE (v_status = 'all' OR m.status = v_status)
    ORDER BY m.matched_at DESC, m.moderation_keyword_match_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

CREATE OR REPLACE FUNCTION review_keyword_match(
    p_admin_user_id BIGINT,
    p_match_id BIGINT,
    p_decision TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_decision TEXT := lower(trim(COALESCE(p_decision, '')));
    v_match moderation_keyword_match%ROWTYPE;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF v_decision NOT IN ('reviewed', 'dismissed') THEN
        RAISE EXCEPTION 'Decision must be reviewed or dismissed';
    END IF;

    UPDATE moderation_keyword_match m
    SET status = v_decision
    WHERE m.moderation_keyword_match_id = p_match_id AND m.status <> v_decision
    RETURNING * INTO v_match;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    INSERT INTO moderation_log(admin_user_id, post_id, comment_id, action, reason)
    VALUES (p_admin_user_id, v_match.post_id, v_match.comment_id,
            CASE v_decision WHEN 'dismissed' THEN 'dismiss' ELSE 'review' END,
            'Keyword match ' || p_match_id || ' ' || v_decision);
    RETURN TRUE;
END;
$$;

-- Triggers. A problem inside the filter must never stop someone from
-- posting, so failures are logged as warnings instead of raised.
CREATE OR REPLACE FUNCTION trg_post_keyword_filter()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = 'published' AND NEW.deleted_at IS NULL THEN
        BEGIN
            PERFORM apply_keyword_filter_post(NEW.post_id);
        EXCEPTION WHEN OTHERS THEN
            RAISE WARNING 'Keyword filter failed for post %: %', NEW.post_id, SQLERRM;
        END;
    END IF;
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_post_a_keyword_filter ON post;
CREATE TRIGGER trg_post_a_keyword_filter
AFTER INSERT OR UPDATE OF content, status ON post
FOR EACH ROW EXECUTE FUNCTION trg_post_keyword_filter();

CREATE OR REPLACE FUNCTION trg_comment_keyword_filter()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.deleted_at IS NULL THEN
        BEGIN
            PERFORM apply_keyword_filter_comment(NEW.comment_id);
        EXCEPTION WHEN OTHERS THEN
            RAISE WARNING 'Keyword filter failed for comment %: %', NEW.comment_id, SQLERRM;
        END;
    END IF;
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_comment_a_keyword_filter ON comment;
CREATE TRIGGER trg_comment_a_keyword_filter
AFTER INSERT OR UPDATE OF content ON comment
FOR EACH ROW EXECUTE FUNCTION trg_comment_keyword_filter();

-- ============================================================
-- 8. @mentions
-- ============================================================
-- Writing @username in a post or comment records a mention and notifies the
-- person (type 'mention'), once per post/comment, when:
--   * the post is published (drafts and scheduled posts notify on publish)
--   * the person can actually see the post (privacy and blocks respected)
--   * the person has not muted the author (the mention is still recorded)
-- At most 10 people are mentioned per post or comment.

-- Lower-cased usernames in order of first appearance, without the '@'.
-- "a@b" (e-mail style) is not a mention.
CREATE OR REPLACE FUNCTION extract_mentions(p_content TEXT)
RETURNS TEXT[]
LANGUAGE SQL
IMMUTABLE
AS $$
    SELECT COALESCE(array_agg(t.name ORDER BY t.first_pos), ARRAY[]::TEXT[])
    FROM (
        SELECT s.name, s.first_pos
        FROM (
            SELECT lower(m.g[1]) AS name, min(m.ord) AS first_pos
            FROM regexp_matches(
                     COALESCE(p_content, ''),
                     '(?<![A-Za-z0-9_@&])@([A-Za-z0-9_]{3,30})(?![A-Za-z0-9_])',
                     'g') WITH ORDINALITY AS m(g, ord)
            GROUP BY lower(m.g[1])
        ) s
        ORDER BY s.first_pos
        LIMIT 10
    ) t;
$$;

CREATE OR REPLACE FUNCTION sync_post_mentions(p_post_id BIGINT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_post RECORD;
    v_wanted BIGINT[];
BEGIN
    -- Read the CURRENT row (another trigger may have just hidden it).
    SELECT p.post_id, p.user_id, p.content INTO v_post
    FROM post p
    WHERE p.post_id = p_post_id AND p.status = 'published' AND p.deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN;
    END IF;

    SELECT COALESCE(array_agg(u.user_id), ARRAY[]::BIGINT[]) INTO v_wanted
    FROM unnest(extract_mentions(v_post.content)) AS m(name)
    JOIN app_user u ON lower(u.username) = m.name
    WHERE u.user_id <> v_post.user_id
      AND is_active_user(u.user_id)
      AND can_view_post(p_post_id, u.user_id);

    -- Someone whose @mention was edited out loses the mention AND its
    -- notification.
    WITH gone AS (
        DELETE FROM post_mention pm
        WHERE pm.post_id = p_post_id
          AND NOT (pm.mentioned_user_id = ANY (v_wanted))
        RETURNING pm.mentioned_user_id
    )
    DELETE FROM notification n
    USING gone g
    WHERE n.recipient_user_id = g.mentioned_user_id
      AND n.post_id = p_post_id
      AND n.comment_id IS NULL
      AND n.notification_type = 'mention';

    WITH ins AS (
        INSERT INTO post_mention(post_id, mentioned_user_id)
        SELECT p_post_id, w.uid FROM unnest(v_wanted) AS w(uid)
        ON CONFLICT DO NOTHING
        RETURNING mentioned_user_id
    )
    INSERT INTO notification(recipient_user_id, actor_user_id, post_id, notification_type)
    SELECT ins.mentioned_user_id, v_post.user_id, p_post_id, 'mention'
    FROM ins
    WHERE NOT EXISTS (SELECT 1 FROM mute mu
                      WHERE mu.muter_id = ins.mentioned_user_id
                        AND mu.muted_id = v_post.user_id);
END;
$$;

CREATE OR REPLACE FUNCTION sync_comment_mentions(p_comment_id BIGINT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_comment RECORD;
    v_wanted BIGINT[];
BEGIN
    SELECT c.comment_id, c.post_id, c.user_id, c.content INTO v_comment
    FROM comment c
    WHERE c.comment_id = p_comment_id AND c.deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN;
    END IF;

    SELECT COALESCE(array_agg(u.user_id), ARRAY[]::BIGINT[]) INTO v_wanted
    FROM unnest(extract_mentions(v_comment.content)) AS m(name)
    JOIN app_user u ON lower(u.username) = m.name
    WHERE u.user_id <> v_comment.user_id
      AND is_active_user(u.user_id)
      AND can_view_post(v_comment.post_id, u.user_id)
      AND NOT is_blocked_between(u.user_id, v_comment.user_id);

    WITH gone AS (
        DELETE FROM comment_mention cm
        WHERE cm.comment_id = p_comment_id
          AND NOT (cm.mentioned_user_id = ANY (v_wanted))
        RETURNING cm.mentioned_user_id
    )
    DELETE FROM notification n
    USING gone g
    WHERE n.recipient_user_id = g.mentioned_user_id
      AND n.comment_id = p_comment_id
      AND n.notification_type = 'mention';

    WITH ins AS (
        INSERT INTO comment_mention(comment_id, mentioned_user_id)
        SELECT p_comment_id, w.uid FROM unnest(v_wanted) AS w(uid)
        ON CONFLICT DO NOTHING
        RETURNING mentioned_user_id
    )
    INSERT INTO notification(recipient_user_id, actor_user_id, post_id,
                             comment_id, notification_type)
    SELECT ins.mentioned_user_id, v_comment.user_id, v_comment.post_id,
           p_comment_id, 'mention'
    FROM ins
    WHERE NOT EXISTS (SELECT 1 FROM mute mu
                      WHERE mu.muter_id = ins.mentioned_user_id
                        AND mu.muted_id = v_comment.user_id);
END;
$$;

CREATE OR REPLACE FUNCTION trg_post_mentions()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    BEGIN
        PERFORM sync_post_mentions(NEW.post_id);
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'Mention sync failed for post %: %', NEW.post_id, SQLERRM;
    END;
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_post_b_mentions ON post;
CREATE TRIGGER trg_post_b_mentions
AFTER INSERT OR UPDATE OF content, status, visibility, deleted_at ON post
FOR EACH ROW EXECUTE FUNCTION trg_post_mentions();

CREATE OR REPLACE FUNCTION trg_comment_mentions()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    BEGIN
        PERFORM sync_comment_mentions(NEW.comment_id);
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'Mention sync failed for comment %: %', NEW.comment_id, SQLERRM;
    END;
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_comment_b_mentions ON comment;
CREATE TRIGGER trg_comment_b_mentions
AFTER INSERT OR UPDATE OF content, deleted_at ON comment
FOR EACH ROW EXECUTE FUNCTION trg_comment_mentions();

-- The "Mentions" tab: posts and comments that mention the user, newest
-- first, limited to what the user can still see.
CREATE OR REPLACE FUNCTION get_mentions(
    p_user_id BIGINT,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    mention_type TEXT, post_id BIGINT, comment_id BIGINT, author_id BIGINT,
    username TEXT, display_name TEXT, avatar_url TEXT, content TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 100 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT x.mention_type, x.post_id, x.comment_id, x.author_id,
           u.username::TEXT, u.display_name::TEXT, u.avatar_url::TEXT,
           x.content, x.created_at
    FROM (
        SELECT 'post'::TEXT AS mention_type, p.post_id, NULL::BIGINT AS comment_id,
               p.user_id AS author_id, p.content::TEXT AS content,
               p.created_at AS created_at
        FROM post_mention pm
        JOIN post p ON p.post_id = pm.post_id
        WHERE pm.mentioned_user_id = p_user_id
          AND can_view_post(p.post_id, p_user_id)
        UNION ALL
        SELECT 'comment', c.post_id, c.comment_id, c.user_id, c.content::TEXT, c.created_at
        FROM comment_mention cm
        JOIN comment c ON c.comment_id = cm.comment_id
        WHERE cm.mentioned_user_id = p_user_id
          AND can_view_comment(c.comment_id, p_user_id)
          AND NOT is_blocked_between(p_user_id, c.user_id)
    ) x
    JOIN app_user u ON u.user_id = x.author_id
    ORDER BY x.created_at DESC, x.post_id DESC, x.comment_id DESC NULLS LAST
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Username autocomplete for the "@" picker while typing. People the typist
-- follows come first.
CREATE OR REPLACE FUNCTION suggest_mentions(
    p_user_id BIGINT,
    p_prefix TEXT,
    p_limit INTEGER DEFAULT 8
)
RETURNS TABLE(user_id BIGINT, username TEXT, display_name TEXT, avatar_url TEXT)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_prefix TEXT := lower(regexp_replace(trim(COALESCE(p_prefix, '')), '^@+', ''));
    v_like TEXT;
BEGIN
    IF p_limit < 1 OR p_limit > 20 THEN
        RAISE EXCEPTION 'Invalid limit';
    END IF;
    IF length(v_prefix) < 1 OR length(v_prefix) > 30 THEN
        RETURN;
    END IF;
    v_like := replace(replace(replace(v_prefix, '\', '\\'), '%', '\%'), '_', '\_');
    RETURN QUERY
    SELECT u.user_id, u.username::TEXT, u.display_name::TEXT, u.avatar_url::TEXT
    FROM app_user u
    WHERE lower(u.username) LIKE v_like || '%' ESCAPE '\'
      AND u.is_suspended = FALSE
      AND u.account_deleted_at IS NULL
      AND u.user_id <> p_user_id
      AND NOT is_blocked_between(p_user_id, u.user_id)
    ORDER BY EXISTS (SELECT 1 FROM follow f
                     WHERE f.follower_id = p_user_id AND f.followed_id = u.user_id) DESC,
             u.follower_count DESC, u.username
    LIMIT p_limit;
END;
$$;

-- ============================================================
-- 9. Sticky Notes (bookmarks)
-- ============================================================
-- A Sticky Note is a private bookmark on a post, with an optional short
-- label only the owner sees. Posts that later become invisible (deleted,
-- hidden, made private, blocked) simply drop out of the list.

CREATE OR REPLACE FUNCTION add_sticky_note(
    p_user_id BIGINT,
    p_post_id BIGINT,
    p_note TEXT DEFAULT NULL
)
RETURNS TABLE(sticky_note_id BIGINT, created_at TIMESTAMPTZ, is_new BOOLEAN)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_note TEXT := NULLIF(trim(COALESCE(p_note, '')), '');
    v_id BIGINT;
    v_created TIMESTAMPTZ;
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to save posts';
    END IF;
    IF NOT can_view_post(p_post_id, p_user_id) THEN
        RAISE EXCEPTION 'Post does not exist or is not visible to this user';
    END IF;
    IF v_note IS NOT NULL AND length(v_note) > 280 THEN
        RAISE EXCEPTION 'A Sticky Note label must be 280 characters or fewer';
    END IF;

    SELECT sn.sticky_note_id, sn.created_at INTO v_id, v_created
    FROM sticky_note sn
    WHERE sn.user_id = p_user_id AND sn.post_id = p_post_id;
    IF FOUND THEN
        IF v_note IS NOT NULL THEN
            UPDATE sticky_note sn SET note = v_note WHERE sn.sticky_note_id = v_id;
        END IF;
        RETURN QUERY SELECT v_id, v_created, FALSE;
        RETURN;
    END IF;

    INSERT INTO sticky_note(user_id, post_id, note)
    VALUES (p_user_id, p_post_id, v_note)
    ON CONFLICT ON CONSTRAINT uq_sticky_note_user_post DO NOTHING
    RETURNING sticky_note.sticky_note_id, sticky_note.created_at
    INTO v_id, v_created;
    IF v_id IS NULL THEN
        SELECT sn.sticky_note_id, sn.created_at INTO v_id, v_created
        FROM sticky_note sn
        WHERE sn.user_id = p_user_id AND sn.post_id = p_post_id;
        RETURN QUERY SELECT v_id, v_created, FALSE;
        RETURN;
    END IF;
    RETURN QUERY SELECT v_id, v_created, TRUE;
END;
$$;

-- Sets the label exactly: NULL or '' clears it. FALSE if there is no Sticky
-- Note on that post.
CREATE OR REPLACE FUNCTION update_sticky_note(
    p_user_id BIGINT,
    p_post_id BIGINT,
    p_note TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_note TEXT := NULLIF(trim(COALESCE(p_note, '')), '');
BEGIN
    IF v_note IS NOT NULL AND length(v_note) > 280 THEN
        RAISE EXCEPTION 'A Sticky Note label must be 280 characters or fewer';
    END IF;
    UPDATE sticky_note
    SET note = v_note
    WHERE user_id = p_user_id AND post_id = p_post_id;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION remove_sticky_note(p_user_id BIGINT, p_post_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM sticky_note sn
    WHERE sn.user_id = p_user_id AND sn.post_id = p_post_id;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION has_sticky_note(p_user_id BIGINT, p_post_id BIGINT)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (SELECT 1 FROM sticky_note sn
                   WHERE sn.user_id = p_user_id AND sn.post_id = p_post_id);
$$;

-- The user's Sticky Notes, newest first. p_search (optional) filters on the
-- label or the post text.
CREATE OR REPLACE FUNCTION get_sticky_notes(
    p_user_id BIGINT,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0,
    p_search TEXT DEFAULT NULL
)
RETURNS TABLE(
    sticky_note_id BIGINT, note TEXT, saved_at TIMESTAMPTZ,
    post_id BIGINT, author_id BIGINT, username TEXT, display_name TEXT,
    avatar_url TEXT, content TEXT, like_count BIGINT, comment_count BIGINT,
    repost_count BIGINT, post_created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_like TEXT;
BEGIN
    IF p_limit < 1 OR p_limit > 100 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF NULLIF(trim(COALESCE(p_search, '')), '') IS NOT NULL THEN
        v_like := '%' || replace(replace(replace(lower(trim(p_search)), '\', '\\'), '%', '\%'), '_', '\_') || '%';
    END IF;
    RETURN QUERY
    SELECT sn.sticky_note_id, sn.note::TEXT, sn.created_at,
           p.post_id, p.user_id, u.username::TEXT, u.display_name::TEXT,
           u.avatar_url::TEXT, p.content::TEXT,
           p.like_count::BIGINT, p.comment_count::BIGINT, p.repost_count::BIGINT,
           p.created_at
    FROM sticky_note sn
    JOIN post p ON p.post_id = sn.post_id
    JOIN app_user u ON u.user_id = p.user_id
    WHERE sn.user_id = p_user_id
      AND can_view_post(p.post_id, p_user_id)
      AND (v_like IS NULL
           OR lower(COALESCE(sn.note, '')) LIKE v_like ESCAPE '\'
           OR lower(p.content) LIKE v_like ESCAPE '\')
    ORDER BY sn.created_at DESC, sn.sticky_note_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- ============================================================
-- 10. Notifications: list, count, mark read, delete, prune
-- ============================================================
-- Notifications are hidden (not deleted) when their post/comment has been
-- removed, the actor is suspended/deleted, or the actor is blocked.

CREATE OR REPLACE FUNCTION get_notifications(
    p_user_id BIGINT,
    p_only_unread BOOLEAN DEFAULT FALSE,
    p_limit INTEGER DEFAULT 30,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    notification_id BIGINT, notification_type TEXT, actor_id BIGINT,
    actor_username TEXT, actor_display_name TEXT, actor_avatar_url TEXT,
    post_id BIGINT, comment_id BIGINT, snippet TEXT,
    created_at TIMESTAMPTZ, read_at TIMESTAMPTZ, is_read BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 200 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT n.notification_id, n.notification_type::TEXT, n.actor_user_id,
           a.username::TEXT, a.display_name::TEXT, a.avatar_url::TEXT,
           n.post_id, n.comment_id,
           left(COALESCE(c.content, p.content), 100)::TEXT,
           n.created_at, n.read_at, (n.read_at IS NOT NULL)
    FROM notification n
    LEFT JOIN app_user a ON a.user_id = n.actor_user_id
    LEFT JOIN post p ON p.post_id = n.post_id
    LEFT JOIN comment c ON c.comment_id = n.comment_id
    WHERE n.recipient_user_id = p_user_id
      AND (n.post_id IS NULL OR p.deleted_at IS NULL)
      AND (n.comment_id IS NULL OR c.deleted_at IS NULL)
      AND (n.actor_user_id IS NULL
           OR (a.is_suspended = FALSE AND a.account_deleted_at IS NULL
               AND NOT is_blocked_between(p_user_id, n.actor_user_id)))
      AND (NOT COALESCE(p_only_unread, FALSE) OR n.read_at IS NULL)
    ORDER BY n.created_at DESC, n.notification_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- Same visibility rules as get_notifications, so the badge matches the list.
CREATE OR REPLACE FUNCTION get_unread_notification_count(p_user_id BIGINT)
RETURNS BIGINT
LANGUAGE SQL
STABLE
AS $$
    SELECT count(*)::BIGINT
    FROM notification n
    LEFT JOIN app_user a ON a.user_id = n.actor_user_id
    LEFT JOIN post p ON p.post_id = n.post_id
    LEFT JOIN comment c ON c.comment_id = n.comment_id
    WHERE n.recipient_user_id = p_user_id
      AND n.read_at IS NULL
      AND (n.post_id IS NULL OR p.deleted_at IS NULL)
      AND (n.comment_id IS NULL OR c.deleted_at IS NULL)
      AND (n.actor_user_id IS NULL
           OR (a.is_suspended = FALSE AND a.account_deleted_at IS NULL
               AND NOT is_blocked_between(p_user_id, n.actor_user_id)));
$$;

CREATE OR REPLACE FUNCTION mark_notification_read(p_user_id BIGINT, p_notification_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE notification
    SET read_at = CURRENT_TIMESTAMP
    WHERE notification_id = p_notification_id
      AND recipient_user_id = p_user_id
      AND read_at IS NULL;
    RETURN FOUND;
END;
$$;

-- Returns how many were marked.
CREATE OR REPLACE FUNCTION mark_all_notifications_read(p_user_id BIGINT)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE notification
    SET read_at = CURRENT_TIMESTAMP
    WHERE recipient_user_id = p_user_id AND read_at IS NULL;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION delete_notification(p_user_id BIGINT, p_notification_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM notification
    WHERE notification_id = p_notification_id AND recipient_user_id = p_user_id;
    RETURN FOUND;
END;
$$;

-- Housekeeping: removes notifications older than the given number of days.
CREATE OR REPLACE FUNCTION prune_notifications(p_older_than_days INTEGER DEFAULT 90)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    IF p_older_than_days < 7 THEN
        RAISE EXCEPTION 'Refusing to prune notifications younger than 7 days';
    END IF;
    DELETE FROM notification
    WHERE created_at < CURRENT_TIMESTAMP - make_interval(days => p_older_than_days);
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

-- ============================================================
-- 11. Scheduling
-- ============================================================
-- publish_scheduled_posts() (from NoteNet.sql) must run about once a minute;
-- run_daily_maintenance() once a day. If the pg_cron extension is available
-- they are scheduled below. If not (Neon free plans, plain Postgres...), call
-- them from your backend instead - a Cloudflare Worker cron trigger that
-- runs  SELECT publish_scheduled_posts();  every minute and
-- SELECT run_daily_maintenance();  once a day does the same job.

CREATE OR REPLACE FUNCTION run_daily_maintenance()
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_pruned INTEGER;
    v_purged INTEGER;
BEGIN
    v_pruned := prune_notifications(90);
    v_purged := purge_deleted_accounts(30);
    RETURN jsonb_build_object(
        'notifications_pruned', v_pruned,
        'accounts_purged', v_purged,
        'ran_at', CURRENT_TIMESTAMP);
END;
$$;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_cron') THEN
            BEGIN
                CREATE EXTENSION pg_cron;
            EXCEPTION WHEN OTHERS THEN
                RAISE NOTICE 'pg_cron could not be enabled here: %', SQLERRM;
            END;
        END IF;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        BEGIN
            EXECUTE format('SELECT cron.schedule(%L, %L, %L)',
                'notenet-publish-scheduled', '* * * * *',
                'SELECT publish_scheduled_posts()');
            EXECUTE format('SELECT cron.schedule(%L, %L, %L)',
                'notenet-daily-maintenance', '15 3 * * *',
                'SELECT run_daily_maintenance()');
            RAISE NOTICE 'pg_cron jobs scheduled (publish every minute, maintenance daily at 03:15).';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'pg_cron is installed but the jobs could not be scheduled: %', SQLERRM;
        END;
    ELSE
        RAISE NOTICE 'pg_cron is not available. Call publish_scheduled_posts() every minute and run_daily_maintenance() once a day from your backend.';
    END IF;
END;
$$;

-- The widening helper was only needed while this script ran.
DROP FUNCTION IF EXISTS notenet_widen_check(REGCLASS, TEXT, TEXT[]);

COMMIT;

-- ============================================================
-- END OF NOTENET PART 2
--
-- Quick reference (all functions take the acting user's id first or as a
-- named parameter; your backend must supply the AUTHENTICATED user's id):
--   Accounts      register_user, get_user_for_login, check_username_available,
--                 get_user_profile, update_profile, change_password,
--                 change_email, delete_account, restore_account
--   People        follow_user, unfollow_user, respond_follow_request,
--                 get_follow_requests, get_followers, get_following,
--                 get_relationship, block_user, unblock_user,
--                 get_blocked_users, mute_user, unmute_user, get_muted_users
--   Comments      like_comment, unlike_comment, get_comment_likes,
--                 edit_comment, delete_comment, restore_comment
--   Search        search_posts, search_users, search_hashtags, suggest_mentions
--   Reports       report_post, report_comment
--   Mentions      get_mentions
--   Sticky Notes  add_sticky_note, update_sticky_note, remove_sticky_note,
--                 has_sticky_note, get_sticky_notes
--   Notifications get_notifications, get_unread_notification_count,
--                 mark_notification_read, mark_all_notifications_read,
--                 delete_notification
--   Admin         suspend_user, unsuspend_user, set_user_role,
--                 get_suspended_users, get_moderation_queue,
--                 get_moderation_log, review_report, dismiss_reports,
--                 moderate_comment, get_flagged_comments,
--                 add_moderation_keyword, deactivate_moderation_keyword,
--                 get_moderation_keywords, rescan_content_for_keyword,
--                 get_keyword_matches, review_keyword_match
--   Scheduler     publish_scheduled_posts (every minute),
--                 run_daily_maintenance (daily), purge_deleted_accounts
--
-- Search is case-insensitive full text (English). Posts and comments by
-- admins are exempt from the keyword filter. Mentions are limited to 10
-- people per post or comment.
-- ============================================================
