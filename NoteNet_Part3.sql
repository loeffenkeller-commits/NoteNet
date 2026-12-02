-- ============================================================
-- NoteNet: Part 3 - Communities ("algorithms"), Lenses, Mixed Feed,
--                   Name Colors, Chat, MonoQuestion, TheTalk, LoveNote
-- PostgreSQL / PLpgSQL
--
-- Run AFTER social_media_schema.sql, NoteNet.sql and NoteNet_Part2.sql,
-- in the same database. Safe to re-run: tables/columns/indexes use
-- IF NOT EXISTS, functions use CREATE OR REPLACE, seed rows use
-- ON CONFLICT DO NOTHING (so names/descriptions you edit are kept),
-- triggers are dropped and recreated.
--
-- WHAT THIS FILE ADDS
--    1. Communities (the "algorithms"): about 80 seeded from your list,
--       membership, one community per post, opposing-community links
--    2. Lenses (renamed hashtags): official lens per community, user-made
--       lenses, language lenses, "last used" defaults, lens picker
--    3. Posting into a community, moving a post, "wrong community" reports
--    4. Mixed feed: pick several communities; posts whose lenses point at
--       another of your communities rank higher
--    5. Community search with an editable alias table (e.g. "anti-gay" ->
--       Traditionalist, Conservative, Red Pill)
--    6. Name colors (1 week rule, 1 per month, lost after 4 months away)
--    7. Chat rooms: public chat, one chat per community, one MonoQuestion
--       discussion room per community per month, TheTalk rooms
--    8. MonoQuestion (monthly question) and Monoplace (18+ answers)
--    9. TheTalk (monthly vote, winner speaks)
--   10. LoveNote (1 heart per month, receiver speaks first), close friends,
--       relationship lock (dating / married)
--   11. Desk settings (4 UI modes, layout JSON, read language, feed set)
--   12. Translation cache + daily budget counter (the Worker does the
--       actual translating)
--   13. Reports and moderation for the new content types, rabbit holes
--   14. Monthly maintenance (pg_cron job when available)
--
-- SCHEMA ASSUMPTIONS
--   * Same as Part 2. New tables are named community, community_member,
--     lens, post_lens, chat_room, chat_message, ... If your own schema
--     already has a table with one of these names and different columns,
--     rename one of them before running.
--   * app_user has birthday and role_id; role has a row named 'child'.
--   * Desk / relationship / language settings are columns added to YOUR
--     user_settings table (its language column is the reading language).
--   * LoveNotes are SILENT by default: the heart just appears on the
--     Desk, with no bell notification (setting 'lovenote_notifies').
--     To add a bell notification as well:
--       UPDATE notenet_setting SET setting_value = 'true'
--       WHERE setting_key = 'lovenote_notifies';
--     notification.actor_user_id is NULL for an anonymous LoveNote, which
--     your schema allows.
--
-- DESIGN NOTES
--   * Posting into a community does NOT require membership. The point of
--     the divide is that a post can be written from outside (an "anti"
--     post is filed with the community it argues for). Everything is
--     readable by everyone; only chat needs membership.
--   * Chat in a community needs an ACTIVE NAME COLOR for that community
--     (your rule). One switch turns this off:
--       UPDATE notenet_setting SET setting_value = 'false'
--       WHERE setting_key = 'chat_requires_name_color';
--   * Calendar months (UTC) are used for "once a month" (name color change,
--     LoveNote, MonoQuestion, TheTalk).
--   * TheTalk: ONE vote per account per month, across all communities (the
--     wording of your spec). One vote per community instead would need a
--     small change to cast_thetalk_vote() and to the key of thetalk_vote.
--   * Re-running this file puts back seed rows you deleted (communities,
--     search aliases, language lenses, settings). Rows you EDITED are kept.
--   * Anonymous LoveNotes: only admins can look up the sender, and every
--     lookup is written to item_moderation_log.
--
-- SECURITY
-- Like the earlier files, these functions trust the user IDs they are
-- given. Call them only from your trusted backend after it has
-- authenticated the caller.
-- ============================================================

BEGIN;

-- ============================================================
-- 0. Helper used while this script runs (same as Part 2)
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

    IF v_kind = 'e' THEN
        FOREACH v_val IN ARRAY p_values LOOP
            EXECUTE format('ALTER TYPE %s ADD VALUE IF NOT EXISTS %L', v_type, v_val);
        END LOOP;
        RETURN;
    END IF;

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
-- 1. Schema
-- ============================================================

-- Tunable numbers and switches (change with set_notenet_setting()).
CREATE TABLE IF NOT EXISTS notenet_setting (
    setting_key VARCHAR(60) PRIMARY KEY,
    setting_value TEXT NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO notenet_setting(setting_key, setting_value) VALUES
    ('chat_requires_name_color',   'true'),
    ('name_color_min_days',        '7'),
    ('name_color_lapse_months',    '4'),
    ('thetalk_min_member_days',    '7'),
    ('post_move_minutes',          '15'),
    ('chat_rate_limit_per_minute', '15'),
    ('translation_daily_limit',    '2500'),
    ('lovenote_notifies',          'false')
ON CONFLICT (setting_key) DO NOTHING;

-- The "algorithms".
CREATE TABLE IF NOT EXISTS community (
    community_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    slug VARCHAR(60) NOT NULL UNIQUE
        CHECK (slug = lower(slug) AND slug ~ '^[a-z0-9][a-z0-9-]*$'),
    name VARCHAR(80) NOT NULL,
    description TEXT,
    category VARCHAR(20) NOT NULL
        CHECK (category IN ('political','lgbtqia','religious','lifestyle',
                            'internet','tech','hobby','ideological')),
    name_color VARCHAR(40),
    notice TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_by BIGINT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    search_vector TSVECTOR
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_community_name ON community (lower(name));
CREATE UNIQUE INDEX IF NOT EXISTS uq_community_name_color
    ON community (lower(name_color)) WHERE name_color IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_community_search ON community USING GIN (search_vector);

-- left_at IS NULL means "currently a member". joined_at is the start of the
-- current stretch of membership (it is kept when someone re-joins within
-- the lapse window). color_lost is set when someone returns after more
-- than 4 months away.
CREATE TABLE IF NOT EXISTS community_member (
    user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    community_id BIGINT NOT NULL REFERENCES community(community_id) ON DELETE CASCADE,
    joined_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    left_at TIMESTAMPTZ,
    color_lost BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (user_id, community_id)
);
CREATE INDEX IF NOT EXISTS idx_community_member_active
    ON community_member (community_id) WHERE left_at IS NULL;

-- Known opposites ("Feminist opposes Men's rights"). Information only: it
-- is shown on the community page and used for rabbit holes. It never
-- routes a post anywhere.
CREATE TABLE IF NOT EXISTS community_relation (
    community_id BIGINT NOT NULL REFERENCES community(community_id) ON DELETE CASCADE,
    related_id BIGINT NOT NULL REFERENCES community(community_id) ON DELETE CASCADE,
    kind VARCHAR(10) NOT NULL DEFAULT 'opposes' CHECK (kind IN ('opposes')),
    PRIMARY KEY (community_id, related_id, kind),
    CHECK (community_id <> related_id)
);

-- Search words that point at communities. alias is stored in the
-- normalized form (lower case, punctuation turned into spaces).
CREATE TABLE IF NOT EXISTS search_alias (
    alias VARCHAR(80) NOT NULL,
    community_id BIGINT NOT NULL REFERENCES community(community_id) ON DELETE CASCADE,
    rank SMALLINT NOT NULL DEFAULT 1,
    PRIMARY KEY (alias, community_id)
);

-- Lenses. kind 'community' = the official lens of a community (same name),
-- 'topic' = made by a user or admin, 'language' = a language tag.
CREATE TABLE IF NOT EXISTS lens (
    lens_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    slug VARCHAR(80) NOT NULL UNIQUE CHECK (slug = lower(slug) AND slug <> ''),
    name VARCHAR(60) NOT NULL,
    kind VARCHAR(10) NOT NULL CHECK (kind IN ('community','topic','language')),
    community_id BIGINT REFERENCES community(community_id) ON DELETE CASCADE,
    language_code VARCHAR(10),
    status VARCHAR(10) NOT NULL DEFAULT 'active' CHECK (status IN ('active','hidden')),
    use_count INTEGER NOT NULL DEFAULT 0,
    created_by BIGINT REFERENCES app_user(user_id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (kind <> 'community' OR community_id IS NOT NULL),
    CHECK (kind <> 'language' OR language_code IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_lens_community ON lens (community_id) WHERE community_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_lens_use ON lens (use_count DESC);
CREATE UNIQUE INDEX IF NOT EXISTS uq_lens_community_official
    ON lens (community_id) WHERE kind = 'community';
CREATE UNIQUE INDEX IF NOT EXISTS uq_lens_language
    ON lens (language_code) WHERE kind = 'language';

CREATE TABLE IF NOT EXISTS post_lens (
    post_id BIGINT NOT NULL REFERENCES post(post_id) ON DELETE CASCADE,
    lens_id BIGINT NOT NULL REFERENCES lens(lens_id) ON DELETE CASCADE,
    PRIMARY KEY (post_id, lens_id)
);
CREATE INDEX IF NOT EXISTS idx_post_lens_lens ON post_lens (lens_id, post_id DESC);

-- Every post lives in exactly one community. Posts made before Part 3 stay
-- NULL and simply do not show in community pages or the mixed feed.
ALTER TABLE post ADD COLUMN IF NOT EXISTS community_id BIGINT REFERENCES community(community_id);
CREATE INDEX IF NOT EXISTS idx_post_community_created
    ON post (community_id, created_at DESC) WHERE community_id IS NOT NULL;

-- Desk, relationship and "what I used last" settings. These live in YOUR
-- user_settings table: the columns below are added to it, and its existing
-- language column is the language the person reads in. A row is created the
-- first time one of these settings is saved.
ALTER TABLE user_settings
    ADD COLUMN IF NOT EXISTS relationship_status VARCHAR(10) NOT NULL DEFAULT 'none'
        CHECK (relationship_status IN ('none','dating','married')),
    ADD COLUMN IF NOT EXISTS relationship_changed_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS ui_mode VARCHAR(16) NOT NULL DEFAULT 'standard_desk'
        CHECK (ui_mode IN ('custom_desk','standard_desk','custom_plain','standard_plain')),
    ADD COLUMN IF NOT EXISTS last_community_id BIGINT
        REFERENCES community(community_id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS last_lens_ids BIGINT[] NOT NULL DEFAULT '{}',
    ADD COLUMN IF NOT EXISTS desk_layout JSONB NOT NULL DEFAULT '{}'::jsonb
        CHECK (octet_length(desk_layout::text) <= 65536),
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP;

-- The communities a user chose to scroll together.
CREATE TABLE IF NOT EXISTS user_feed_community (
    user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    community_id BIGINT NOT NULL REFERENCES community(community_id) ON DELETE CASCADE,
    added_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, community_id)
);

CREATE TABLE IF NOT EXISTS close_friend (
    owner_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    friend_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (owner_id, friend_id),
    CHECK (owner_id <> friend_id)
);
CREATE INDEX IF NOT EXISTS idx_close_friend_friend ON close_friend (friend_id);

-- The chosen name color. community_id NULL = no color on. last_applied_at
-- enforces "one change per calendar month".
CREATE TABLE IF NOT EXISTS user_name_color (
    user_id BIGINT PRIMARY KEY REFERENCES app_user(user_id) ON DELETE CASCADE,
    community_id BIGINT REFERENCES community(community_id) ON DELETE SET NULL,
    last_applied_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS chat_room (
    room_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    kind VARCHAR(12) NOT NULL CHECK (kind IN ('public','community','monoquestion','thetalk')),
    community_id BIGINT REFERENCES community(community_id) ON DELETE CASCADE,
    month_start DATE,
    name VARCHAR(100) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (kind = 'public' OR community_id IS NOT NULL),
    CHECK (kind IN ('public','community') OR month_start IS NOT NULL)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_chat_room
    ON chat_room (kind, COALESCE(community_id, 0), COALESCE(month_start, DATE '1900-01-01'));

CREATE TABLE IF NOT EXISTS chat_message (
    message_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    room_id BIGINT NOT NULL REFERENCES chat_room(room_id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    content VARCHAR(500) NOT NULL,
    name_color VARCHAR(40),
    shared_post_id BIGINT REFERENCES post(post_id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    moderation_hidden_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_chat_message_room ON chat_message (room_id, message_id DESC);
CREATE INDEX IF NOT EXISTS idx_chat_message_user_time ON chat_message (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS mono_question (
    question_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    month_start DATE NOT NULL UNIQUE,
    question_text VARCHAR(500) NOT NULL,
    created_by BIGINT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (month_start = date_trunc('month', month_start)::date)
);

CREATE TABLE IF NOT EXISTS monoplace_answer (
    answer_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    question_id BIGINT NOT NULL REFERENCES mono_question(question_id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    content VARCHAR(2000) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    edited_at TIMESTAMPTZ,
    deleted_at TIMESTAMPTZ,
    moderation_hidden_at TIMESTAMPTZ,
    UNIQUE (question_id, user_id)
);

CREATE TABLE IF NOT EXISTS thetalk_vote (
    month_start DATE NOT NULL,
    voter_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    candidate_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    community_id BIGINT NOT NULL REFERENCES community(community_id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (month_start, voter_id),
    CHECK (voter_id <> candidate_id)
);
CREATE INDEX IF NOT EXISTS idx_thetalk_vote_tally
    ON thetalk_vote (month_start, community_id, candidate_id);

CREATE TABLE IF NOT EXISTS thetalk_winner (
    month_start DATE NOT NULL,
    community_id BIGINT NOT NULL REFERENCES community(community_id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    votes INTEGER NOT NULL,
    finalized_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (month_start, community_id)
);

CREATE TABLE IF NOT EXISTS lovenote (
    lovenote_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    sender_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    receiver_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    note VARCHAR(500) NOT NULL,
    is_anonymous BOOLEAN NOT NULL DEFAULT FALSE,
    month_start DATE NOT NULL,
    status VARCHAR(8) NOT NULL DEFAULT 'open' CHECK (status IN ('open','closed','hidden')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (sender_id, month_start),
    CHECK (sender_id <> receiver_id)
);
CREATE INDEX IF NOT EXISTS idx_lovenote_receiver ON lovenote (receiver_id, created_at DESC);

CREATE TABLE IF NOT EXISTS lovenote_message (
    message_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    lovenote_id BIGINT NOT NULL REFERENCES lovenote(lovenote_id) ON DELETE CASCADE,
    author_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    content VARCHAR(500) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_lovenote_message ON lovenote_message (lovenote_id, message_id);

-- Reports for the new content types (posts and comments keep using the
-- report table from the base schema).
CREATE TABLE IF NOT EXISTS item_report (
    item_report_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    reporter_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE CASCADE,
    target_type VARCHAR(20) NOT NULL
        CHECK (target_type IN ('lens','chat_message','monoplace_answer','lovenote','wrong_community')),
    target_id BIGINT NOT NULL,
    reason VARCHAR(30) NOT NULL,
    details TEXT,
    suggested_community_id BIGINT REFERENCES community(community_id) ON DELETE SET NULL,
    status VARCHAR(10) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','acted','dismissed')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    reviewed_by BIGINT,
    reviewed_at TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_item_report_pending
    ON item_report (reporter_id, target_type, target_id) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS idx_item_report_queue
    ON item_report (status, created_at DESC);

-- No foreign keys on purpose: the log must survive removal of the item.
CREATE TABLE IF NOT EXISTS item_moderation_log (
    log_id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    admin_user_id BIGINT NOT NULL,
    target_type VARCHAR(20) NOT NULL,
    target_id BIGINT NOT NULL,
    action VARCHAR(20) NOT NULL,
    reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS translation_cache (
    content_type VARCHAR(20) NOT NULL
        CHECK (content_type IN ('post','comment','chat_message','monoplace_answer')),
    content_id BIGINT NOT NULL,
    lang VARCHAR(10) NOT NULL,
    source_hash TEXT NOT NULL,
    source_lang VARCHAR(10),
    translated_text TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (content_type, content_id, lang)
);

CREATE TABLE IF NOT EXISTS translation_usage (
    day DATE PRIMARY KEY,
    calls INTEGER NOT NULL DEFAULT 0,
    chars BIGINT NOT NULL DEFAULT 0
);

-- Allow the new notification types in whatever CHECK constraint / enum the
-- base schema uses. A failure here only prints a notice.
DO $$
BEGIN
    BEGIN
        PERFORM notenet_widen_check('notification', 'notification_type',
            ARRAY['lovenote','thetalk_winner']);
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Could not extend notification.notification_type: %', SQLERRM;
    END;
END;
$$;

-- ============================================================
-- 2. Small helpers
-- ============================================================

CREATE OR REPLACE FUNCTION notenet_setting_int(p_key TEXT, p_default INTEGER)
RETURNS INTEGER
LANGUAGE SQL
STABLE
AS $$
    SELECT COALESCE(
        (SELECT CASE WHEN s.setting_value ~ '^[0-9]+$' THEN s.setting_value::INTEGER END
         FROM notenet_setting s WHERE s.setting_key = p_key),
        p_default);
$$;

CREATE OR REPLACE FUNCTION notenet_setting_bool(p_key TEXT, p_default BOOLEAN)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT COALESCE(
        (SELECT lower(trim(s.setting_value)) IN ('true','t','1','yes','on')
         FROM notenet_setting s WHERE s.setting_key = p_key),
        p_default);
$$;

CREATE OR REPLACE FUNCTION set_notenet_setting(
    p_admin_user_id BIGINT, p_key TEXT, p_value TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_value IS NULL OR length(trim(p_value)) = 0 THEN
        RAISE EXCEPTION 'A value is required';
    END IF;
    UPDATE notenet_setting
    SET setting_value = trim(p_value), updated_at = CURRENT_TIMESTAMP
    WHERE setting_key = p_key;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION get_notenet_settings(p_admin_user_id BIGINT)
RETURNS TABLE(setting_key VARCHAR, setting_value TEXT, updated_at TIMESTAMPTZ)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    RETURN QUERY
    SELECT s.setting_key, s.setting_value, s.updated_at
    FROM notenet_setting s ORDER BY s.setting_key;
END;
$$;

-- Age in whole years (NULL when the user does not exist).
CREATE OR REPLACE FUNCTION user_age(p_user_id BIGINT)
RETURNS INTEGER
LANGUAGE SQL
STABLE
AS $$
    SELECT date_part('year', age(CURRENT_DATE, u.birthday))::INTEGER
    FROM app_user u WHERE u.user_id = p_user_id;
$$;

-- 18 or older AND not in the 'child' role.
CREATE OR REPLACE FUNCTION is_adult_user(p_user_id BIGINT)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT COALESCE(
        (SELECT date_part('year', age(CURRENT_DATE, u.birthday)) >= 18 AND r.name <> 'child'
         FROM app_user u JOIN role r ON r.role_id = u.role_id
         WHERE u.user_id = p_user_id),
        FALSE);
$$;

-- First day of the (UTC) calendar month containing p_ts.
CREATE OR REPLACE FUNCTION month_start_of(p_ts TIMESTAMPTZ)
RETURNS DATE
LANGUAGE SQL
STABLE
AS $$
    SELECT date_trunc('month', timezone('UTC', p_ts))::DATE;
$$;

CREATE OR REPLACE FUNCTION current_month_start()
RETURNS DATE
LANGUAGE SQL
STABLE
AS $$
    SELECT month_start_of(CURRENT_TIMESTAMP);
$$;

-- "Anti-Gay", "anti_gay", "ANTI gay!" -> 'anti gay'
CREATE OR REPLACE FUNCTION normalize_search_term(p_text TEXT)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
AS $$
    SELECT trim(regexp_replace(
               regexp_replace(
                   regexp_replace(lower(COALESCE(p_text, '')), '[-_+]+', ' ', 'g'),
                   '[[:punct:]]+', '', 'g'),
               '[[:space:]]+', ' ', 'g'));
$$;

-- "Men's Rights" -> 'mens-rights'; works for any script (only spaces and
-- ASCII punctuation are turned into hyphens).
CREATE OR REPLACE FUNCTION slugify_text(p_text TEXT)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
AS $$
    SELECT trim(both '-' FROM regexp_replace(
               lower(translate(COALESCE(p_text, ''), '''’', '')),
               '[[:space:][:punct:]]+', '-', 'g'));
$$;

-- ============================================================
-- 3. Triggers
-- ============================================================

CREATE OR REPLACE FUNCTION maintain_lens_use_count()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE lens SET use_count = use_count + 1 WHERE lens_id = NEW.lens_id;
        RETURN NEW;
    ELSE
        UPDATE lens SET use_count = GREATEST(use_count - 1, 0) WHERE lens_id = OLD.lens_id;
        RETURN OLD;
    END IF;
END;
$$;

DROP TRIGGER IF EXISTS trg_post_lens_count ON post_lens;
CREATE TRIGGER trg_post_lens_count
AFTER INSERT OR DELETE ON post_lens
FOR EACH ROW EXECUTE FUNCTION maintain_lens_use_count();

CREATE OR REPLACE FUNCTION refresh_community_search_vector()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.search_vector := to_tsvector('simple',
        COALESCE(NEW.name, '') || ' ' || COALESCE(NEW.description, ''));
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_community_search_vector ON community;
CREATE TRIGGER trg_community_search_vector
BEFORE INSERT OR UPDATE OF name, description ON community
FOR EACH ROW EXECUTE FUNCTION refresh_community_search_vector();

-- Every community gets its own chat room.
CREATE OR REPLACE FUNCTION create_community_room()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO chat_room(kind, community_id, name)
    VALUES ('community', NEW.community_id, left(NEW.name || ' chat', 100))
    ON CONFLICT DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_community_room ON community;
CREATE TRIGGER trg_community_room
AFTER INSERT ON community
FOR EACH ROW EXECUTE FUNCTION create_community_room();

-- Every community also gets its official lens (same name).
CREATE OR REPLACE FUNCTION create_community_lens()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO lens(slug, name, kind, community_id)
    VALUES (NEW.slug, left(NEW.name, 60), 'community', NEW.community_id)
    ON CONFLICT DO NOTHING;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_community_lens ON community;
CREATE TRIGGER trg_community_lens
AFTER INSERT ON community
FOR EACH ROW EXECUTE FUNCTION create_community_lens();

-- Public chat room (one).
INSERT INTO chat_room(kind, name) VALUES ('public', 'Public chat')
ON CONFLICT DO NOTHING;

-- ============================================================
-- 4. Communities: seed data
-- ============================================================

CREATE OR REPLACE FUNCTION default_community_color(p_community_id BIGINT)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
AS $$
    SELECT format('hsl(%s %s%% %s%%)',
                  round(mod(p_community_id * 137.508, 360.0), 1),
                  (ARRAY[70, 62, 78])[((p_community_id % 3)::INTEGER) + 1],
                  (ARRAY[55, 46, 66])[((p_community_id % 3)::INTEGER) + 1]);
$$;

-- "Anti-gay", "Anti-transgender" and "Anti-LGBTQ+" are not communities:
-- they live inside Traditionalist (see the search aliases further down).
INSERT INTO community(slug, name, category, description)
SELECT v.slug, v.name, v.category, v.description
FROM (VALUES
    ('progressive',        'Progressive',        'political', 'Progressive politics and social reform.'),
    ('conservative',       'Conservative',       'political', 'Conservative politics, tradition and gradual change.'),
    ('libertarian',        'Libertarian',        'political', 'Individual liberty and small government.'),
    ('socialist',          'Socialist',          'political', 'Socialist politics and shared ownership.'),
    ('communist',          'Communist',          'political', 'Communist theory, history and politics.'),
    ('nationalist',        'Nationalist',        'political', 'National identity, sovereignty and patriotism.'),
    ('environmentalist',   'Environmentalist',   'political', 'Nature, climate and conservation.'),
    ('feminist',           'Feminist',           'political', 'Feminism and gender equality.'),
    ('mens-rights',        'Men''s rights',      'political', 'Men''s issues and rights.'),
    ('centrist',           'Centrist',           'political', 'Moderate and middle-ground politics.'),
    ('traditionalist',     'Traditionalist',     'political', 'Traditional values, family, faith and custom, including views on marriage and gender.'),
    ('anti-globalist',     'Anti-globalist',     'political', 'Skepticism of globalization and global institutions.'),
    ('anti-establishment', 'Anti-establishment', 'political', 'Distrust of institutions and those in power.'),
    ('capitalist',         'Capitalist',         'political', 'Free markets, business and enterprise.'),
    ('authoritarian',      'Authoritarian',      'political', 'Strong central authority and order.'),
    ('globalist',          'Globalist',          'political', 'International cooperation, trade and global institutions.'),
    ('industrialist',      'Industrialist',      'political', 'Industry, manufacturing and economic growth.'),

    ('lesbian',            'Lesbian',            'lgbtqia',   'Lesbian life and community.'),
    ('gay',                'Gay',                'lgbtqia',   'Gay life and community.'),
    ('bisexual',           'Bisexual',           'lgbtqia',   'Bisexual life and community.'),
    ('transgender',        'Transgender',        'lgbtqia',   'Transgender life and community.'),
    ('queer',              'Queer',              'lgbtqia',   'Queer life and community.'),
    ('asexual',            'Asexual',            'lgbtqia',   'Asexual life and community.'),

    ('christian',          'Christian',          'religious', 'Christian faith and community.'),
    ('muslim',             'Muslim',             'religious', 'Muslim faith and community.'),
    ('jewish',             'Jewish',             'religious', 'Jewish faith, culture and community.'),
    ('hindu',              'Hindu',              'religious', 'Hindu faith and community.'),
    ('buddhist',           'Buddhist',           'religious', 'Buddhist faith and practice.'),
    ('atheist',            'Atheist',            'religious', 'Atheism and nonbelief.'),
    ('agnostic',           'Agnostic',           'religious', 'Agnosticism and open questions about belief.'),
    ('spiritualist',       'Spiritualist',       'religious', 'Spirituality outside organized religion.'),
    ('philosophy',         'Philosophy',         'religious', 'Philosophy, ethics and the big questions.'),
    ('religious',          'Religious',          'religious', 'Religion and faith of every kind.'),
    ('anti-religious',     'Anti-religious',     'religious', 'Arguments against religion.'),

    ('looksmaxxing',       'Looksmaxxing',       'lifestyle', 'Improving appearance.'),
    ('red-pill',           'Red Pill',           'lifestyle', 'Discussion of the red pill worldview.'),
    ('black-pill',         'Black Pill',         'lifestyle', 'Discussion of the black pill worldview.'),
    ('incel',              'Incel',              'lifestyle', 'The involuntary celibacy community.'),
    ('mens-self-improvement','Men''s self-improvement','lifestyle','Self-improvement for men.'),
    ('fitness',            'Fitness',            'lifestyle', 'Exercise, health and training.'),
    ('bodybuilding',       'Bodybuilding',       'lifestyle', 'Lifting, physique and competition.'),
    ('minimalism',         'Minimalism',         'lifestyle', 'Living with less.'),
    ('parenting',          'Parenting',          'lifestyle', 'Raising kids.'),
    ('personal-finance',   'Personal finance',   'lifestyle', 'Budgeting, saving and investing.'),

    ('gamers',             'Gamers',             'internet',  'Video games and gaming culture.'),
    ('anime',              'Anime',              'internet',  'Anime series and films.'),
    ('manga',              'Manga',              'internet',  'Manga and Japanese comics.'),
    ('memes',              'Memes',              'internet',  'Memes and internet humor.'),
    ('streamers',          'Streamers',          'internet',  'Live streaming and streamers.'),
    ('content-creators',   'Content creators',   'internet',  'Making and growing online content.'),
    ('k-pop',              'K-pop',              'internet',  'Korean pop music and idols.'),
    ('fandoms',            'Fandoms',            'internet',  'Fan communities for shows, books and games.'),
    ('goth',               'Goth',               'internet',  'Goth music, style and culture.'),
    ('emo',                'Emo',                'internet',  'Emo music, style and culture.'),
    ('punk',               'Punk',               'internet',  'Punk music, style and culture.'),
    ('hip-hop',            'Hip-hop',            'internet',  'Hip-hop music and culture.'),
    ('metalheads',         'Metalheads',         'internet',  'Metal music and culture.'),
    ('cosplay',            'Cosplay',            'internet',  'Costumes, crafting and conventions.'),
    ('conspiracy',         'Conspiracy',         'internet',  'Conspiracy theories and alternative explanations.'),

    ('programmers',        'Programmers',        'tech',      'Software development.'),
    ('ai-enthusiasts',     'AI enthusiasts',     'tech',      'Artificial intelligence and machine learning.'),
    ('cryptocurrency',     'Cryptocurrency',     'tech',      'Crypto, blockchains and trading.'),
    ('pc-enthusiasts',     'PC enthusiasts',     'tech',      'PC building and hardware.'),
    ('cybersecurity',      'Cybersecurity',      'tech',      'Security, privacy and defense.'),
    ('open-source',        'Open source',        'tech',      'Open-source software and communities.'),
    ('anti-technology',    'Anti-technology',    'tech',      'Skepticism of modern technology.'),
    ('anti-ai',            'Anti-AI',            'tech',      'Concerns about and opposition to AI.'),
    ('anti-cryptocurrency','Anti-cryptocurrency','tech',      'Skepticism of cryptocurrency.'),

    ('sports-fans',        'Sports fans',        'hobby',     'Teams, games and sports talk.'),
    ('music-enthusiasts',  'Music enthusiasts',  'hobby',     'Listening, playing and discovering music.'),
    ('books',              'Books',              'hobby',     'Reading and book talk.'),
    ('photography',        'Photography',        'hobby',     'Cameras and photos.'),
    ('digital-artists',    'Digital artists',    'hobby',     'Digital art and illustration.'),
    ('diy',                'DIY',                'hobby',     'Making and fixing things yourself.'),
    ('car-enthusiasts',    'Car enthusiasts',    'hobby',     'Cars, driving and builds.'),
    ('outdoor-enthusiasts','Outdoor enthusiasts','hobby',     'Hiking, camping and the outdoors.'),
    ('cooking',            'Cooking',            'hobby',     'Recipes and kitchen craft.'),
    ('true-crime',         'True crime',         'hobby',     'Real criminal cases and investigations.'),
    ('paranormal',         'Paranormal',         'hobby',     'Ghosts, the unexplained and the supernatural.'),
    ('survivalism',        'Survivalism',        'hobby',     'Preparedness and survival skills.'),

    ('anti-immigration',   'Anti-immigration',   'ideological','Opposition to current immigration levels or policy.'),
    ('anti-capitalist',    'Anti-capitalist',    'ideological','Opposition to capitalism.'),
    ('anti-vaccine',       'Anti-vaccine',       'ideological','Skepticism of vaccines and vaccine mandates.')
) AS v(slug, name, category, description)
ON CONFLICT DO NOTHING;

-- Unique colors for communities that have none yet.
UPDATE community
SET name_color = default_community_color(community_id)
WHERE name_color IS NULL;

-- Support line shown above the two communities where it matters most.
UPDATE community
SET notice = 'If things feel heavy right now, you can call or text 988 (US Suicide & Crisis Lifeline) at any time.'
WHERE slug IN ('incel', 'black-pill') AND notice IS NULL;

-- Known opposites, taken from the "(Anti-...)" notes in the spec. These are
-- shown on the community page; they never move a post.
INSERT INTO community_relation(community_id, related_id, kind)
SELECT a.community_id, b.community_id, 'opposes'
FROM (VALUES
    ('progressive','conservative'), ('conservative','progressive'),
    ('libertarian','authoritarian'), ('authoritarian','libertarian'),
    ('socialist','capitalist'), ('communist','capitalist'),
    ('capitalist','socialist'), ('capitalist','communist'),
    ('nationalist','globalist'), ('globalist','nationalist'),
    ('environmentalist','industrialist'), ('industrialist','environmentalist'),
    ('feminist','mens-rights'), ('feminist','black-pill'), ('mens-rights','feminist'),
    ('atheist','religious'), ('religious','atheist'),
    ('anti-globalist','globalist'), ('anti-religious','religious'),
    ('anti-capitalist','capitalist'), ('anti-ai','ai-enthusiasts'),
    ('anti-cryptocurrency','cryptocurrency')
) AS v(a_slug, b_slug)
JOIN community a ON a.slug = v.a_slug
JOIN community b ON b.slug = v.b_slug
ON CONFLICT DO NOTHING;

-- Search words that lead to communities. Edit freely with
-- add_search_alias() / remove_search_alias().
INSERT INTO search_alias(alias, community_id, rank)
SELECT v.alias, c.community_id, v.rank
FROM (VALUES
    ('anti gay','traditionalist',1), ('anti gay','conservative',2), ('anti gay','red-pill',3),
    ('antigay','traditionalist',1), ('antigay','conservative',2), ('antigay','red-pill',3),
    ('anti transgender','traditionalist',1), ('anti transgender','conservative',2), ('anti transgender','red-pill',3),
    ('anti trans','traditionalist',1), ('anti trans','conservative',2), ('anti trans','red-pill',3),
    ('anti lgbtq','traditionalist',1), ('anti lgbtq','conservative',2), ('anti lgbtq','red-pill',3),
    ('anti lgbt','traditionalist',1), ('anti lgbt','conservative',2), ('anti lgbt','red-pill',3),
    ('anti lgbtqia','traditionalist',1), ('anti lgbtqia','conservative',2), ('anti lgbtqia','red-pill',3)
) AS v(alias, slug, rank)
JOIN community c ON c.slug = v.slug
ON CONFLICT DO NOTHING;

-- Language lenses (code = ISO 639-1; add more with create_language_lens).
INSERT INTO lens(slug, name, kind, language_code)
VALUES
    ('lang-en','English','language','en'), ('lang-es','Spanish','language','es'),
    ('lang-fr','French','language','fr'), ('lang-de','German','language','de'),
    ('lang-pt','Portuguese','language','pt'), ('lang-it','Italian','language','it'),
    ('lang-nl','Dutch','language','nl'), ('lang-sv','Swedish','language','sv'),
    ('lang-pl','Polish','language','pl'), ('lang-ru','Russian','language','ru'),
    ('lang-uk','Ukrainian','language','uk'), ('lang-tr','Turkish','language','tr'),
    ('lang-ar','Arabic','language','ar'), ('lang-he','Hebrew','language','he'),
    ('lang-fa','Persian','language','fa'), ('lang-hi','Hindi','language','hi'),
    ('lang-bn','Bengali','language','bn'), ('lang-ur','Urdu','language','ur'),
    ('lang-zh','Chinese','language','zh'), ('lang-ja','Japanese','language','ja'),
    ('lang-ko','Korean','language','ko'), ('lang-vi','Vietnamese','language','vi'),
    ('lang-th','Thai','language','th'), ('lang-id','Indonesian','language','id'),
    ('lang-tl','Tagalog','language','tl'), ('lang-el','Greek','language','el'),
    ('lang-cs','Czech','language','cs'), ('lang-ro','Romanian','language','ro'),
    ('lang-hu','Hungarian','language','hu'), ('lang-fi','Finnish','language','fi')
ON CONFLICT DO NOTHING;

-- ============================================================
-- 5. Communities: reading, admin, membership
-- ============================================================

CREATE OR REPLACE FUNCTION get_communities(
    p_viewer_id BIGINT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_include_inactive BOOLEAN DEFAULT FALSE
)
RETURNS TABLE(
    community_id BIGINT, slug VARCHAR, name VARCHAR, description TEXT,
    category VARCHAR, name_color VARCHAR, notice TEXT, is_active BOOLEAN,
    member_count BIGINT, post_count BIGINT, is_member BOOLEAN,
    member_since TIMESTAMPTZ, opposes TEXT[]
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT c.community_id, c.slug, c.name, c.description, c.category,
           c.name_color, c.notice, c.is_active,
           (SELECT count(*) FROM community_member m
            JOIN app_user u ON u.user_id = m.user_id
            WHERE m.community_id = c.community_id AND m.left_at IS NULL
              AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL),
           (SELECT count(*) FROM post p
            WHERE p.community_id = c.community_id AND p.deleted_at IS NULL
              AND p.status = 'published' AND p.visibility = 'public'),
           EXISTS (SELECT 1 FROM community_member m
                   WHERE m.community_id = c.community_id
                     AND m.user_id = p_viewer_id AND m.left_at IS NULL),
           (SELECT m.joined_at FROM community_member m
            WHERE m.community_id = c.community_id
              AND m.user_id = p_viewer_id AND m.left_at IS NULL),
           COALESCE((SELECT array_agg(o.name::TEXT ORDER BY o.name)
                     FROM community_relation r
                     JOIN community o ON o.community_id = r.related_id
                     WHERE r.community_id = c.community_id AND r.kind = 'opposes'),
                    ARRAY[]::TEXT[])
    FROM community c
    WHERE (p_category IS NULL OR c.category = p_category)
      AND (c.is_active OR COALESCE(p_include_inactive, FALSE))
    ORDER BY c.category, c.name;
END;
$$;

CREATE OR REPLACE FUNCTION get_community(
    p_community_id BIGINT,
    p_viewer_id BIGINT DEFAULT NULL
)
RETURNS TABLE(
    community_id BIGINT, slug VARCHAR, name VARCHAR, description TEXT,
    category VARCHAR, name_color VARCHAR, notice TEXT, is_active BOOLEAN,
    member_count BIGINT, post_count BIGINT, is_member BOOLEAN,
    member_since TIMESTAMPTZ, opposes TEXT[]
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT g.community_id, g.slug, g.name, g.description, g.category,
           g.name_color, g.notice, g.is_active, g.member_count, g.post_count,
           g.is_member, g.member_since, g.opposes
    FROM get_communities(p_viewer_id, NULL, TRUE) g
    WHERE g.community_id = p_community_id;
END;
$$;

CREATE OR REPLACE FUNCTION find_community(p_slug TEXT)
RETURNS BIGINT
LANGUAGE SQL
STABLE
AS $$
    SELECT c.community_id FROM community c WHERE c.slug = lower(trim(COALESCE(p_slug, '')));
$$;

CREATE OR REPLACE FUNCTION create_community(
    p_admin_user_id BIGINT,
    p_name TEXT,
    p_category TEXT,
    p_description TEXT DEFAULT NULL,
    p_name_color TEXT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_name TEXT := trim(COALESCE(p_name, ''));
    v_slug TEXT;
    v_id BIGINT;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF length(v_name) < 2 OR length(v_name) > 80 THEN
        RAISE EXCEPTION 'A community name must contain 2 to 80 characters';
    END IF;
    v_slug := slugify_text(v_name);
    IF v_slug !~ '^[a-z0-9][a-z0-9-]*$' OR length(v_slug) > 60 THEN
        RAISE EXCEPTION 'Use letters and numbers in the community name (the web address is made from it)';
    END IF;
    IF EXISTS (SELECT 1 FROM community WHERE slug = v_slug OR lower(name) = lower(v_name)) THEN
        RAISE EXCEPTION 'A community with this name already exists';
    END IF;
    IF EXISTS (SELECT 1 FROM lens WHERE slug = v_slug) THEN
        RAISE EXCEPTION 'A lens with this name already exists; rename or remove it first';
    END IF;
    IF p_category IS NULL OR p_category NOT IN
           ('political','lgbtqia','religious','lifestyle','internet','tech','hobby','ideological') THEN
        RAISE EXCEPTION 'Category must be one of: political, lgbtqia, religious, lifestyle, internet, tech, hobby, ideological';
    END IF;

    BEGIN
        INSERT INTO community(slug, name, category, description, name_color, created_by)
        VALUES (v_slug, v_name, p_category, NULLIF(trim(COALESCE(p_description, '')), ''),
                NULLIF(trim(COALESCE(p_name_color, '')), ''), p_admin_user_id)
        RETURNING community_id INTO v_id;
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'That name or color is already used by another community';
    END;

    UPDATE community SET name_color = default_community_color(community_id)
    WHERE community_id = v_id AND name_color IS NULL;
    RETURN v_id;
END;
$$;

-- NULL leaves a field unchanged; an empty string clears description/notice.
CREATE OR REPLACE FUNCTION update_community(
    p_admin_user_id BIGINT,
    p_community_id BIGINT,
    p_name TEXT DEFAULT NULL,
    p_description TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_name_color TEXT DEFAULT NULL,
    p_notice TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_name IS NOT NULL AND (length(trim(p_name)) < 2 OR length(trim(p_name)) > 80) THEN
        RAISE EXCEPTION 'A community name must contain 2 to 80 characters';
    END IF;
    IF p_category IS NOT NULL AND p_category NOT IN
           ('political','lgbtqia','religious','lifestyle','internet','tech','hobby','ideological') THEN
        RAISE EXCEPTION 'Category must be one of: political, lgbtqia, religious, lifestyle, internet, tech, hobby, ideological';
    END IF;
    BEGIN
        UPDATE community c
        SET name = COALESCE(NULLIF(trim(p_name), ''), c.name),
            description = CASE WHEN p_description IS NULL THEN c.description
                               ELSE NULLIF(trim(p_description), '') END,
            category = COALESCE(p_category, c.category),
            name_color = COALESCE(NULLIF(trim(p_name_color), ''), c.name_color),
            notice = CASE WHEN p_notice IS NULL THEN c.notice
                          ELSE NULLIF(trim(p_notice), '') END
        WHERE c.community_id = p_community_id;
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'That name or color is already used by another community';
    END;
    RETURN FOUND;
END;
$$;

-- A deactivated community stays readable but accepts no new posts or members.
CREATE OR REPLACE FUNCTION set_community_active(
    p_admin_user_id BIGINT, p_community_id BIGINT, p_active BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    UPDATE community SET is_active = COALESCE(p_active, TRUE)
    WHERE community_id = p_community_id;
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION set_community_opposite(
    p_admin_user_id BIGINT, p_community_id BIGINT, p_opposes_id BIGINT, p_on BOOLEAN DEFAULT TRUE
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_community_id = p_opposes_id THEN
        RAISE EXCEPTION 'A community cannot oppose itself';
    END IF;
    IF COALESCE(p_on, TRUE) THEN
        INSERT INTO community_relation(community_id, related_id, kind)
        VALUES (p_community_id, p_opposes_id, 'opposes') ON CONFLICT DO NOTHING;
    ELSE
        DELETE FROM community_relation
        WHERE community_id = p_community_id AND related_id = p_opposes_id AND kind = 'opposes';
    END IF;
    RETURN TRUE;
END;
$$;

-- Returns 'joined', 'rejoined' (back within the lapse window, nothing lost),
-- 'restarted' (back after the lapse window: the week starts again) or
-- 'already_member'.
CREATE OR REPLACE FUNCTION join_community(p_user_id BIGINT, p_community_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_m community_member%ROWTYPE;
    v_lapse INTEGER := notenet_setting_int('name_color_lapse_months', 4);
    v_min INTEGER := notenet_setting_int('name_color_min_days', 7);
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to join';
    END IF;
    PERFORM 1 FROM community WHERE community_id = p_community_id AND is_active;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Community not found';
    END IF;

    SELECT * INTO v_m FROM community_member
    WHERE user_id = p_user_id AND community_id = p_community_id FOR UPDATE;
    IF NOT FOUND THEN
        INSERT INTO community_member(user_id, community_id) VALUES (p_user_id, p_community_id);
        RETURN 'joined';
    END IF;
    IF v_m.left_at IS NULL THEN
        RETURN 'already_member';
    END IF;
    IF v_m.left_at > CURRENT_TIMESTAMP - make_interval(months => v_lapse) THEN
        UPDATE community_member SET left_at = NULL
        WHERE user_id = p_user_id AND community_id = p_community_id;
        RETURN 'rejoined';
    END IF;
    UPDATE community_member
    SET joined_at = CURRENT_TIMESTAMP,
        left_at = NULL,
        color_lost = v_m.color_lost
                     OR (v_m.joined_at + make_interval(days => v_min) <= v_m.left_at)
    WHERE user_id = p_user_id AND community_id = p_community_id;
    RETURN 'restarted';
END;
$$;

CREATE OR REPLACE FUNCTION leave_community(p_user_id BIGINT, p_community_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE community_member SET left_at = CURRENT_TIMESTAMP
    WHERE user_id = p_user_id AND community_id = p_community_id AND left_at IS NULL;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    UPDATE user_name_color SET community_id = NULL
    WHERE user_id = p_user_id AND community_id = p_community_id;
    DELETE FROM thetalk_vote v
    WHERE v.voter_id = p_user_id AND v.community_id = p_community_id
      AND v.month_start = current_month_start()
      AND NOT EXISTS (SELECT 1 FROM thetalk_winner w
                      WHERE w.month_start = v.month_start AND w.community_id = v.community_id);
    RETURN TRUE;
END;
$$;

-- Members as other people see them. Private accounts are listed only for
-- people who follow them (and for the owner and admins).
CREATE OR REPLACE FUNCTION get_community_members(
    p_community_id BIGINT,
    p_viewer_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    user_id BIGINT, username VARCHAR, display_name VARCHAR, avatar_url TEXT,
    member_since TIMESTAMPTZ, name_color VARCHAR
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
    SELECT u.user_id, u.username, u.display_name, u.avatar_url, m.joined_at,
           get_active_name_color(u.user_id, p_community_id)::VARCHAR
    FROM community_member m
    JOIN app_user u ON u.user_id = m.user_id
    WHERE m.community_id = p_community_id AND m.left_at IS NULL
      AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL
      AND (p_viewer_id IS NULL OR NOT is_blocked_between(p_viewer_id, u.user_id))
      AND (u.is_private = FALSE
           OR u.user_id = p_viewer_id
           OR is_admin(p_viewer_id)
           OR EXISTS (SELECT 1 FROM follow f
                      WHERE f.follower_id = p_viewer_id AND f.followed_id = u.user_id))
    ORDER BY m.joined_at, u.user_id
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- ============================================================
-- 6. Name colors
-- ============================================================
-- Rules (all numbers can be changed in notenet_setting):
--   * a color unlocks after 7 days as a member of that community
--   * only one color is on at a time; it can be set or changed once per
--     calendar month
--   * leaving a community turns its color off
--   * after more than 4 months away the color is lost; rejoining starts the
--     week again and the color comes back at the END of that month

-- When the user may start using this community's color (NULL when they are
-- not a current member).
CREATE OR REPLACE FUNCTION color_eligible_at(p_user_id BIGINT, p_community_id BIGINT)
RETURNS TIMESTAMPTZ
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_m community_member%ROWTYPE;
    v_ready TIMESTAMPTZ;
BEGIN
    SELECT * INTO v_m FROM community_member
    WHERE user_id = p_user_id AND community_id = p_community_id AND left_at IS NULL;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    v_ready := v_m.joined_at + make_interval(days => notenet_setting_int('name_color_min_days', 7));
    IF v_m.color_lost THEN
        RETURN (date_trunc('month', timezone('UTC', v_ready)) + INTERVAL '1 month')
               AT TIME ZONE 'UTC';
    END IF;
    RETURN v_ready;
END;
$$;

-- The color shown next to the user's name in this community, or NULL.
CREATE OR REPLACE FUNCTION get_active_name_color(p_user_id BIGINT, p_community_id BIGINT)
RETURNS VARCHAR
LANGUAGE SQL
STABLE
AS $$
    SELECT c.name_color
    FROM user_name_color n
    JOIN community c ON c.community_id = n.community_id
    WHERE n.user_id = p_user_id AND n.community_id = p_community_id
      AND color_eligible_at(p_user_id, p_community_id) <= CURRENT_TIMESTAMP;
$$;

CREATE OR REPLACE FUNCTION apply_name_color(p_user_id BIGINT, p_community_id BIGINT)
RETURNS VARCHAR
LANGUAGE plpgsql
AS $$
DECLARE
    v_ready TIMESTAMPTZ;
    v_last TIMESTAMPTZ;
    v_current BIGINT;
    v_color VARCHAR;
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to do this';
    END IF;
    SELECT c.name_color INTO v_color FROM community c WHERE c.community_id = p_community_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Community not found';
    END IF;
    v_ready := color_eligible_at(p_user_id, p_community_id);
    IF v_ready IS NULL THEN
        RAISE EXCEPTION 'Join this community first';
    END IF;
    IF v_ready > CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'This color unlocks on %', to_char(timezone('UTC', v_ready), 'YYYY-MM-DD');
    END IF;

    SELECT n.community_id, n.last_applied_at INTO v_current, v_last
    FROM user_name_color n WHERE n.user_id = p_user_id FOR UPDATE;
    IF FOUND THEN
        IF v_current = p_community_id THEN
            RETURN v_color;
        END IF;
        IF month_start_of(v_last) >= current_month_start() THEN
            RAISE EXCEPTION 'You already changed your name color this month';
        END IF;
    END IF;

    INSERT INTO user_name_color(user_id, community_id, last_applied_at)
    VALUES (p_user_id, p_community_id, CURRENT_TIMESTAMP)
    ON CONFLICT (user_id) DO UPDATE
        SET community_id = EXCLUDED.community_id,
            last_applied_at = EXCLUDED.last_applied_at;
    RETURN v_color;
END;
$$;

-- Turns the color off. It does not give the monthly change back.
CREATE OR REPLACE FUNCTION clear_name_color(p_user_id BIGINT)
RETURNS BOOLEAN
LANGUAGE SQL
AS $$
    WITH c AS (
        UPDATE user_name_color SET community_id = NULL
        WHERE user_id = p_user_id AND community_id IS NOT NULL
        RETURNING 1)
    SELECT EXISTS (SELECT 1 FROM c);
$$;

CREATE OR REPLACE FUNCTION get_name_color_status(p_user_id BIGINT)
RETURNS TABLE(
    community_id BIGINT, community_name VARCHAR, name_color VARCHAR,
    member_since TIMESTAMPTZ, eligible_at TIMESTAMPTZ, is_unlocked BOOLEAN,
    is_active BOOLEAN, can_apply_now BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_last TIMESTAMPTZ;
    v_current BIGINT;
    v_can_change BOOLEAN;
BEGIN
    SELECT n.community_id, n.last_applied_at INTO v_current, v_last
    FROM user_name_color n WHERE n.user_id = p_user_id;
    v_can_change := v_last IS NULL OR month_start_of(v_last) < current_month_start();

    RETURN QUERY
    SELECT c.community_id, c.name, c.name_color, m.joined_at,
           color_eligible_at(p_user_id, c.community_id),
           color_eligible_at(p_user_id, c.community_id) <= CURRENT_TIMESTAMP,
           v_current IS NOT DISTINCT FROM c.community_id,
           (color_eligible_at(p_user_id, c.community_id) <= CURRENT_TIMESTAMP)
               AND (v_can_change OR v_current IS NOT DISTINCT FROM c.community_id)
    FROM community_member m
    JOIN community c ON c.community_id = m.community_id
    WHERE m.user_id = p_user_id AND m.left_at IS NULL
    ORDER BY m.joined_at, c.name;
END;
$$;

CREATE OR REPLACE FUNCTION get_my_communities(p_user_id BIGINT)
RETURNS TABLE(
    community_id BIGINT, slug VARCHAR, name VARCHAR, name_color VARCHAR,
    member_since TIMESTAMPTZ, color_eligible_at TIMESTAMPTZ, color_active BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT c.community_id, c.slug, c.name, c.name_color, m.joined_at,
           color_eligible_at(p_user_id, c.community_id),
           get_active_name_color(p_user_id, c.community_id) IS NOT NULL
    FROM community_member m
    JOIN community c ON c.community_id = m.community_id
    WHERE m.user_id = p_user_id AND m.left_at IS NULL
    ORDER BY c.name;
END;
$$;

-- ============================================================
-- 7. Lenses
-- ============================================================

-- Gets or creates a lens. Typing a name that already exists (including the
-- official lens of a community) returns the existing lens.
CREATE OR REPLACE FUNCTION create_lens(
    p_user_id BIGINT,
    p_name TEXT,
    p_community_id BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_name TEXT := trim(regexp_replace(regexp_replace(COALESCE(p_name, ''), '^#+', ''),
                                       '[[:space:]]+', ' ', 'g'));
    v_slug TEXT;
    v_id BIGINT;
    v_status VARCHAR;
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to create lenses';
    END IF;
    IF length(v_name) < 2 OR length(v_name) > 30 THEN
        RAISE EXCEPTION 'A lens name must contain 2 to 30 characters';
    END IF;
    v_slug := slugify_text(v_name);
    IF v_slug = '' OR length(v_slug) > 80 THEN
        RAISE EXCEPTION 'A lens name needs letters or numbers';
    END IF;

    SELECT l.lens_id, l.status INTO v_id, v_status FROM lens l WHERE l.slug = v_slug;
    IF FOUND THEN
        IF v_status <> 'active' THEN
            RAISE EXCEPTION 'This lens is not available';
        END IF;
        RETURN v_id;
    END IF;

    IF EXISTS (SELECT 1 FROM check_text_for_keywords(v_name)) THEN
        RAISE EXCEPTION 'This lens name contains a word that is not allowed';
    END IF;
    IF p_community_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM community WHERE community_id = p_community_id AND is_active) THEN
        RAISE EXCEPTION 'Community not found';
    END IF;
    IF NOT is_admin(p_user_id)
       AND (SELECT count(*) FROM lens
            WHERE created_by = p_user_id
              AND created_at > CURRENT_TIMESTAMP - INTERVAL '1 day') >= 20 THEN
        RAISE EXCEPTION 'You can create up to 20 new lenses per day';
    END IF;

    INSERT INTO lens(slug, name, kind, community_id, created_by)
    VALUES (v_slug, v_name, 'topic', p_community_id, p_user_id)
    RETURNING lens_id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION create_language_lens(
    p_admin_user_id BIGINT, p_code TEXT, p_name TEXT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_code TEXT := lower(trim(COALESCE(p_code, '')));
    v_id BIGINT;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF v_code !~ '^[a-z]{2,3}(-[a-z0-9]{2,8})?$' THEN
        RAISE EXCEPTION 'Use a language code such as en, es or pt-br';
    END IF;
    IF length(trim(COALESCE(p_name, ''))) < 2 THEN
        RAISE EXCEPTION 'A language name is required';
    END IF;
    INSERT INTO lens(slug, name, kind, language_code, created_by)
    VALUES ('lang-' || v_code, trim(p_name), 'language', v_code, p_admin_user_id)
    ON CONFLICT DO NOTHING;
    SELECT lens_id INTO v_id FROM lens WHERE kind = 'language' AND language_code = v_code;
    RETURN v_id;
END;
$$;

-- The lens list shown after the user types a community while writing a post:
-- that community's lenses first, then the ones the user used last, then the
-- most used lenses anywhere. p_query narrows by name.
CREATE OR REPLACE FUNCTION get_lens_picker(
    p_community_id BIGINT DEFAULT NULL,
    p_query TEXT DEFAULT NULL,
    p_user_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 30
)
RETURNS TABLE(
    lens_id BIGINT, name VARCHAR, slug VARCHAR, kind VARCHAR,
    community_id BIGINT, community_name VARCHAR, language_code VARCHAR,
    use_count INTEGER, is_home BOOLEAN, is_last_used BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_q TEXT := lower(trim(COALESCE(p_query, '')));
    v_last BIGINT[];
BEGIN
    IF p_limit < 1 OR p_limit > 200 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    SELECT s.last_lens_ids INTO v_last FROM user_settings s WHERE s.user_id = p_user_id;
    v_last := COALESCE(v_last, ARRAY[]::BIGINT[]);

    RETURN QUERY
    SELECT l.lens_id, l.name, l.slug, l.kind, l.community_id, c.name,
           l.language_code, l.use_count,
           COALESCE(l.community_id = p_community_id, FALSE),
           (l.lens_id = ANY(v_last))
    FROM lens l
    LEFT JOIN community c ON c.community_id = l.community_id
    WHERE l.status = 'active'
      AND (v_q = '' OR position(v_q IN lower(l.name)) > 0 OR position(v_q IN l.slug) > 0)
    ORDER BY COALESCE(l.community_id = p_community_id, FALSE) DESC,
             (l.lens_id = ANY(v_last)) DESC,
             l.use_count DESC, l.name
    LIMIT p_limit;
END;
$$;

CREATE OR REPLACE FUNCTION search_lenses(p_query TEXT, p_limit INTEGER DEFAULT 20)
RETURNS TABLE(
    lens_id BIGINT, name VARCHAR, slug VARCHAR, kind VARCHAR,
    community_id BIGINT, use_count INTEGER
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_q TEXT := lower(trim(COALESCE(p_query, '')));
BEGIN
    IF p_limit < 1 OR p_limit > 100 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF v_q = '' THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT l.lens_id, l.name, l.slug, l.kind, l.community_id, l.use_count
    FROM lens l
    WHERE l.status = 'active'
      AND (position(v_q IN lower(l.name)) > 0 OR position(v_q IN l.slug) > 0)
    ORDER BY (lower(l.name) = v_q) DESC, l.use_count DESC, l.name
    LIMIT p_limit;
END;
$$;

-- What a new post should start with: the community and lenses the user
-- used last.
CREATE OR REPLACE FUNCTION get_post_defaults(p_user_id BIGINT)
RETURNS TABLE(
    last_community_id BIGINT, last_community_name VARCHAR,
    lens_ids BIGINT[], lens_names TEXT[]
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT s.last_community_id, c.name,
           COALESCE((SELECT array_agg(l.lens_id ORDER BY l.name) FROM lens l
                     WHERE l.lens_id = ANY(s.last_lens_ids) AND l.status = 'active'),
                    ARRAY[]::BIGINT[]),
           COALESCE((SELECT array_agg(l.name::TEXT ORDER BY l.name) FROM lens l
                     WHERE l.lens_id = ANY(s.last_lens_ids) AND l.status = 'active'),
                    ARRAY[]::TEXT[])
    FROM user_settings s
    LEFT JOIN community c ON c.community_id = s.last_community_id
    WHERE s.user_id = p_user_id;
    IF NOT FOUND THEN
        RETURN QUERY SELECT NULL::BIGINT, NULL::VARCHAR, ARRAY[]::BIGINT[], ARRAY[]::TEXT[];
    END IF;
END;
$$;

-- Replaces the lenses of a post (no permission check; internal).
CREATE OR REPLACE FUNCTION notenet_set_post_lenses(p_post_id BIGINT, p_lens_ids BIGINT[])
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_ids BIGINT[];
    v_valid INTEGER;
    v_lang INTEGER;
BEGIN
    SELECT COALESCE(array_agg(DISTINCT x), ARRAY[]::BIGINT[])
    INTO v_ids
    FROM unnest(COALESCE(p_lens_ids, ARRAY[]::BIGINT[])) AS x
    WHERE x IS NOT NULL;

    IF cardinality(v_ids) > 10 THEN
        RAISE EXCEPTION 'A post can have at most 10 lenses';
    END IF;
    SELECT count(*), count(*) FILTER (WHERE l.kind = 'language')
    INTO v_valid, v_lang
    FROM lens l WHERE l.lens_id = ANY(v_ids) AND l.status = 'active';
    IF v_valid <> cardinality(v_ids) THEN
        RAISE EXCEPTION 'One or more lenses do not exist or are not available';
    END IF;
    IF v_lang > 1 THEN
        RAISE EXCEPTION 'A post can have only one language lens';
    END IF;

    DELETE FROM post_lens pl
    WHERE pl.post_id = p_post_id AND NOT (pl.lens_id = ANY(v_ids));
    INSERT INTO post_lens(post_id, lens_id)
    SELECT p_post_id, x FROM unnest(v_ids) AS x
    ON CONFLICT DO NOTHING;
    RETURN cardinality(v_ids);
END;
$$;

CREATE OR REPLACE FUNCTION set_post_lenses(
    p_post_id BIGINT, p_user_id BIGINT, p_lens_ids BIGINT[]
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_owner BIGINT;
    v_count INTEGER;
BEGIN
    SELECT p.user_id INTO v_owner FROM post p
    WHERE p.post_id = p_post_id AND p.deleted_at IS NULL;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found';
    END IF;
    IF v_owner <> p_user_id AND NOT is_admin(p_user_id) THEN
        RAISE EXCEPTION 'Only the author can change the lenses of a post';
    END IF;
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to do this';
    END IF;
    v_count := notenet_set_post_lenses(p_post_id, p_lens_ids);
    IF v_owner = p_user_id THEN
        INSERT INTO user_settings(user_id, last_lens_ids)
        VALUES (p_user_id, COALESCE(p_lens_ids, ARRAY[]::BIGINT[]))
        ON CONFLICT (user_id) DO UPDATE
            SET last_lens_ids = EXCLUDED.last_lens_ids, updated_at = CURRENT_TIMESTAMP;
    END IF;
    RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION get_post_lenses(p_post_id BIGINT, p_viewer_id BIGINT DEFAULT NULL)
RETURNS TABLE(
    lens_id BIGINT, name VARCHAR, slug VARCHAR, kind VARCHAR,
    community_id BIGINT, language_code VARCHAR
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF NOT can_view_post(p_post_id, p_viewer_id) THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT l.lens_id, l.name, l.slug, l.kind, l.community_id, l.language_code
    FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
    WHERE pl.post_id = p_post_id AND l.status = 'active'
    ORDER BY l.kind, l.name;
END;
$$;

-- ============================================================
-- 8. Posting into a community
-- ============================================================

-- Creates a post in ONE community. The author does not need to be a member
-- (an "anti" post is filed with the community it argues for).
--   p_community_id NULL -> the community used last
--   p_lens_ids NULL     -> the lenses used last; '{}' -> no lenses
-- Everything else works as create_post() in NoteNet.sql.
CREATE OR REPLACE FUNCTION create_community_post(
    p_user_id BIGINT,
    p_community_id BIGINT,
    p_content TEXT,
    p_lens_ids BIGINT[] DEFAULT NULL,
    p_media_urls TEXT[] DEFAULT NULL,
    p_visibility VARCHAR DEFAULT 'public',
    p_is_draft BOOLEAN DEFAULT FALSE,
    p_scheduled_for TIMESTAMPTZ DEFAULT NULL
)
RETURNS TABLE(post_id BIGINT, created_at TIMESTAMPTZ, community_id BIGINT, lens_ids BIGINT[])
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_comm BIGINT := p_community_id;
    v_lenses BIGINT[] := p_lens_ids;
    v_post_id BIGINT;
    v_created TIMESTAMPTZ;
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to post';
    END IF;
    IF v_comm IS NULL THEN
        SELECT s.last_community_id INTO v_comm FROM user_settings s WHERE s.user_id = p_user_id;
    END IF;
    IF v_comm IS NULL THEN
        RAISE EXCEPTION 'Choose a community for this post';
    END IF;
    PERFORM 1 FROM community c WHERE c.community_id = v_comm AND c.is_active;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Community not found';
    END IF;
    IF v_lenses IS NULL THEN
        SELECT COALESCE(array_agg(l.lens_id), ARRAY[]::BIGINT[]) INTO v_lenses
        FROM user_settings s
        JOIN lens l ON l.lens_id = ANY(s.last_lens_ids) AND l.status = 'active'
        WHERE s.user_id = p_user_id;
        v_lenses := COALESCE(v_lenses, ARRAY[]::BIGINT[]);
    END IF;

    SELECT cp.post_id, cp.created_at INTO v_post_id, v_created
    FROM create_post(p_user_id, p_content, p_media_urls, p_visibility,
                     p_is_draft, p_scheduled_for) cp;

    UPDATE post SET community_id = v_comm WHERE post.post_id = v_post_id;
    PERFORM notenet_set_post_lenses(v_post_id, v_lenses);

    INSERT INTO user_settings(user_id, last_community_id, last_lens_ids)
    VALUES (p_user_id, v_comm, v_lenses)
    ON CONFLICT (user_id) DO UPDATE
        SET last_community_id = EXCLUDED.last_community_id,
            last_lens_ids = EXCLUDED.last_lens_ids,
            updated_at = CURRENT_TIMESTAMP;

    RETURN QUERY SELECT v_post_id, v_created, v_comm, v_lenses;
END;
$$;

-- The author can move a post for a few minutes (setting
-- post_move_minutes). Admins can move any post at any time; that is logged.
-- Moving a post closes the open "wrong community" reports about it.
CREATE OR REPLACE FUNCTION move_post_to_community(
    p_post_id BIGINT,
    p_user_id BIGINT,
    p_new_community_id BIGINT,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_post post%ROWTYPE;
    v_admin BOOLEAN := is_admin(p_user_id);
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to do this';
    END IF;
    SELECT * INTO v_post FROM post WHERE post_id = p_post_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found';
    END IF;
    PERFORM 1 FROM community WHERE community_id = p_new_community_id AND is_active;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Community not found';
    END IF;
    IF NOT v_admin THEN
        IF v_post.user_id <> p_user_id THEN
            RAISE EXCEPTION 'Only the author or an admin can move a post';
        END IF;
        IF v_post.created_at < CURRENT_TIMESTAMP
               - make_interval(mins => notenet_setting_int('post_move_minutes', 15)) THEN
            RAISE EXCEPTION 'A post can only be moved in the first % minutes after it is posted',
                notenet_setting_int('post_move_minutes', 15);
        END IF;
    END IF;
    IF v_post.community_id IS NOT DISTINCT FROM p_new_community_id THEN
        RETURN FALSE;
    END IF;

    UPDATE post SET community_id = p_new_community_id WHERE post_id = p_post_id;
    UPDATE item_report
    SET status = 'acted', reviewed_by = p_user_id, reviewed_at = CURRENT_TIMESTAMP
    WHERE target_type = 'wrong_community' AND target_id = p_post_id AND status = 'pending';
    IF v_admin THEN
        INSERT INTO item_moderation_log(admin_user_id, target_type, target_id, action, reason)
        VALUES (p_user_id, 'wrong_community', p_post_id, 'move',
                format('moved from community %s to %s. %s',
                       COALESCE(v_post.community_id::TEXT, 'none'), p_new_community_id,
                       COALESCE(p_reason, '')));
    END IF;
    RETURN TRUE;
END;
$$;

-- ============================================================
-- 9. Reading posts by community / lens, and the mixed feed
-- ============================================================

CREATE OR REPLACE FUNCTION get_community_posts(
    p_community_id BIGINT,
    p_viewer_id BIGINT DEFAULT NULL,
    p_lens_id BIGINT DEFAULT NULL,
    p_sort TEXT DEFAULT 'new',
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    post_id BIGINT, author_id BIGINT, username VARCHAR, display_name VARCHAR,
    avatar_url TEXT, content VARCHAR, like_count INTEGER, comment_count INTEGER,
    repost_count INTEGER, view_count INTEGER, created_at TIMESTAMPTZ,
    community_id BIGINT, community_name VARCHAR, community_slug VARCHAR,
    lens_names TEXT[], language_code VARCHAR,
    user_has_liked BOOLEAN, user_has_reposted BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 200 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF lower(COALESCE(p_sort, 'new')) NOT IN ('new', 'top') THEN
        RAISE EXCEPTION 'Sort must be new or top';
    END IF;
    RETURN QUERY
    SELECT p.post_id, p.user_id, u.username, u.display_name, u.avatar_url,
           p.content, p.like_count, p.comment_count, p.repost_count, p.view_count,
           p.created_at, p.community_id, c.name, c.slug,
           COALESCE((SELECT array_agg(l.name::TEXT ORDER BY l.kind, l.name)
                     FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
                     WHERE pl.post_id = p.post_id AND l.status = 'active'),
                    ARRAY[]::TEXT[]),
           (SELECT l.language_code FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
            WHERE pl.post_id = p.post_id AND l.kind = 'language' LIMIT 1),
           EXISTS (SELECT 1 FROM post_like pl
                   WHERE pl.post_id = p.post_id AND pl.user_id = p_viewer_id),
           EXISTS (SELECT 1 FROM repost rp
                   WHERE rp.post_id = p.post_id AND rp.user_id = p_viewer_id)
    FROM post p
    JOIN app_user u ON u.user_id = p.user_id
    JOIN community c ON c.community_id = p.community_id
    WHERE p.community_id = p_community_id
      AND p.deleted_at IS NULL AND p.status = 'published'
      AND (p_lens_id IS NULL OR EXISTS (SELECT 1 FROM post_lens x
                                        WHERE x.post_id = p.post_id AND x.lens_id = p_lens_id))
      AND NOT EXISTS (SELECT 1 FROM mute m
                      WHERE m.muter_id = p_viewer_id AND m.muted_id = p.user_id)
      AND can_view_post(p.post_id, p_viewer_id)
    ORDER BY CASE WHEN lower(COALESCE(p_sort, 'new')) = 'top'
                  THEN p.like_count + 2 * p.comment_count + 3 * p.repost_count END DESC NULLS LAST,
             p.created_at DESC, p.post_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

CREATE OR REPLACE FUNCTION get_lens_posts(
    p_lens_id BIGINT,
    p_viewer_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    post_id BIGINT, author_id BIGINT, username VARCHAR, display_name VARCHAR,
    avatar_url TEXT, content VARCHAR, like_count INTEGER, comment_count INTEGER,
    repost_count INTEGER, view_count INTEGER, created_at TIMESTAMPTZ,
    community_id BIGINT, community_name VARCHAR, community_slug VARCHAR,
    lens_names TEXT[], language_code VARCHAR,
    user_has_liked BOOLEAN, user_has_reposted BOOLEAN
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
    SELECT p.post_id, p.user_id, u.username, u.display_name, u.avatar_url,
           p.content, p.like_count, p.comment_count, p.repost_count, p.view_count,
           p.created_at, p.community_id, c.name, c.slug,
           COALESCE((SELECT array_agg(l.name::TEXT ORDER BY l.kind, l.name)
                     FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
                     WHERE pl.post_id = p.post_id AND l.status = 'active'),
                    ARRAY[]::TEXT[]),
           (SELECT l.language_code FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
            WHERE pl.post_id = p.post_id AND l.kind = 'language' LIMIT 1),
           EXISTS (SELECT 1 FROM post_like pl
                   WHERE pl.post_id = p.post_id AND pl.user_id = p_viewer_id),
           EXISTS (SELECT 1 FROM repost rp
                   WHERE rp.post_id = p.post_id AND rp.user_id = p_viewer_id)
    FROM post_lens x
    JOIN lens lx ON lx.lens_id = x.lens_id AND lx.status = 'active'
    JOIN post p ON p.post_id = x.post_id
    JOIN app_user u ON u.user_id = p.user_id
    LEFT JOIN community c ON c.community_id = p.community_id
    WHERE x.lens_id = p_lens_id
      AND p.deleted_at IS NULL AND p.status = 'published'
      AND NOT EXISTS (SELECT 1 FROM mute m
                      WHERE m.muter_id = p_viewer_id AND m.muted_id = p.user_id)
      AND can_view_post(p.post_id, p_viewer_id)
    ORDER BY p.created_at DESC, p.post_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- The communities the user scrolls together (max 20). An empty list means
-- "all communities".
CREATE OR REPLACE FUNCTION set_feed_communities(p_user_id BIGINT, p_community_ids BIGINT[])
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_ids BIGINT[];
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to do this';
    END IF;
    SELECT COALESCE(array_agg(DISTINCT x), ARRAY[]::BIGINT[]) INTO v_ids
    FROM unnest(COALESCE(p_community_ids, ARRAY[]::BIGINT[])) AS x WHERE x IS NOT NULL;
    IF cardinality(v_ids) > 20 THEN
        RAISE EXCEPTION 'You can mix at most 20 communities';
    END IF;
    IF (SELECT count(*) FROM community WHERE community_id = ANY(v_ids) AND is_active)
           <> cardinality(v_ids) THEN
        RAISE EXCEPTION 'One or more communities do not exist';
    END IF;
    DELETE FROM user_feed_community
    WHERE user_id = p_user_id AND NOT (community_id = ANY(v_ids));
    INSERT INTO user_feed_community(user_id, community_id)
    SELECT p_user_id, x FROM unnest(v_ids) AS x ON CONFLICT DO NOTHING;
    RETURN cardinality(v_ids);
END;
$$;

CREATE OR REPLACE FUNCTION get_feed_communities(p_user_id BIGINT)
RETURNS TABLE(community_id BIGINT, slug VARCHAR, name VARCHAR, name_color VARCHAR)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT c.community_id, c.slug, c.name, c.name_color
    FROM user_feed_community f JOIN community c ON c.community_id = f.community_id
    WHERE f.user_id = p_user_id
    ORDER BY c.name;
END;
$$;

-- The mixed feed. Posts qualify when they sit in one of the chosen
-- communities, or (p_include_lens_matches) carry the lens of one of them.
-- Ranking = engagement + freshness, plus a boost when a post in one of your
-- communities carries the lens of ANOTHER of your communities (a Progressive
-- post with an Atheist lens, for someone who mixes both). A post from
-- outside your set that only matches by lens gets a smaller boost.
-- p_language_codes (e.g. '{es,en}') keeps only posts in those languages.
CREATE OR REPLACE FUNCTION generate_mixed_feed(
    p_user_id BIGINT,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0,
    p_include_lens_matches BOOLEAN DEFAULT TRUE,
    p_language_codes TEXT[] DEFAULT NULL,
    p_community_ids BIGINT[] DEFAULT NULL,
    p_window_days INTEGER DEFAULT 60
)
RETURNS TABLE(
    post_id BIGINT, author_id BIGINT, username VARCHAR, display_name VARCHAR,
    avatar_url TEXT, content VARCHAR, like_count INTEGER, comment_count INTEGER,
    repost_count INTEGER, view_count INTEGER, created_at TIMESTAMPTZ,
    community_id BIGINT, community_name VARCHAR, community_slug VARCHAR,
    lens_names TEXT[], language_code VARCHAR,
    user_has_liked BOOLEAN, user_has_reposted BOOLEAN,
    score DOUBLE PRECISION, cross_lens_match BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_set BIGINT[];
BEGIN
    IF p_limit < 1 OR p_limit > 200 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF p_window_days < 1 OR p_window_days > 365 THEN
        RAISE EXCEPTION 'The time window must be 1 to 365 days';
    END IF;

    IF p_community_ids IS NOT NULL AND cardinality(p_community_ids) > 0 THEN
        v_set := p_community_ids;
    ELSE
        SELECT COALESCE(array_agg(f.community_id), ARRAY[]::BIGINT[]) INTO v_set
        FROM user_feed_community f WHERE f.user_id = p_user_id;
    END IF;
    IF cardinality(v_set) = 0 THEN
        SELECT COALESCE(array_agg(c.community_id), ARRAY[]::BIGINT[]) INTO v_set
        FROM community c WHERE c.is_active;
    END IF;

    RETURN QUERY
    WITH cand AS (
        SELECT p.post_id AS pid, p.user_id AS aid, u.username AS uname,
               u.display_name AS dname, u.avatar_url AS avatar, p.content AS body,
               p.like_count AS likes, p.comment_count AS comments,
               p.repost_count AS reposts, p.view_count AS views,
               p.created_at AS made_at, p.community_id AS cid,
               c.name AS cname, c.slug AS cslug,
               (p.community_id = ANY(v_set)) AS in_set,
               EXISTS (SELECT 1 FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
                       WHERE pl.post_id = p.post_id AND l.kind = 'community'
                         AND l.status = 'active' AND l.community_id = ANY(v_set)
                         AND l.community_id IS DISTINCT FROM p.community_id) AS lens_hit
        FROM post p
        JOIN app_user u ON u.user_id = p.user_id
        JOIN community c ON c.community_id = p.community_id
        WHERE p.deleted_at IS NULL AND p.status = 'published'
          AND p.created_at > CURRENT_TIMESTAMP - make_interval(days => p_window_days)
          AND (p.community_id = ANY(v_set)
               OR (COALESCE(p_include_lens_matches, TRUE)
                   AND EXISTS (SELECT 1 FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
                               WHERE pl.post_id = p.post_id AND l.kind = 'community'
                                 AND l.status = 'active' AND l.community_id = ANY(v_set))))
          AND (p_language_codes IS NULL
               OR EXISTS (SELECT 1 FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
                          WHERE pl.post_id = p.post_id AND l.kind = 'language'
                            AND l.language_code = ANY(p_language_codes)))
          AND NOT EXISTS (SELECT 1 FROM mute m
                          WHERE m.muter_id = p_user_id AND m.muted_id = p.user_id)
          AND can_view_post(p.post_id, p_user_id)
    )
    SELECT k.pid, k.aid, k.uname, k.dname, k.avatar, k.body, k.likes, k.comments,
           k.reposts, k.views, k.made_at, k.cid, k.cname, k.cslug,
           COALESCE((SELECT array_agg(l.name::TEXT ORDER BY l.kind, l.name)
                     FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
                     WHERE pl.post_id = k.pid AND l.status = 'active'),
                    ARRAY[]::TEXT[]),
           (SELECT l.language_code FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
            WHERE pl.post_id = k.pid AND l.kind = 'language' LIMIT 1),
           EXISTS (SELECT 1 FROM post_like pl WHERE pl.post_id = k.pid AND pl.user_id = p_user_id),
           EXISTS (SELECT 1 FROM repost rp WHERE rp.post_id = k.pid AND rp.user_id = p_user_id),
           (ln(1 + k.likes + 2 * k.comments + 3 * k.reposts)
            + 3 * exp(-extract(epoch FROM (CURRENT_TIMESTAMP - k.made_at)) / 3600.0 / 36.0)
            + CASE WHEN k.in_set AND k.lens_hit THEN 1.5
                   WHEN NOT k.in_set AND k.lens_hit THEN 0.5
                   ELSE 0 END)::DOUBLE PRECISION,
           (k.in_set AND k.lens_hit)
    FROM cand k
    ORDER BY 19 DESC, k.pid DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- ============================================================
-- 10. Community search (with aliases)
-- ============================================================

CREATE OR REPLACE FUNCTION search_communities(
    p_query TEXT,
    p_viewer_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 10
)
RETURNS TABLE(
    community_id BIGINT, slug VARCHAR, name VARCHAR, description TEXT,
    category VARCHAR, name_color VARCHAR, member_count BIGINT,
    is_member BOOLEAN, matched_via TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_q TEXT := normalize_search_term(p_query);
BEGIN
    IF p_limit < 1 OR p_limit > 100 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF v_q = '' THEN
        RETURN;
    END IF;
    RETURN QUERY
    WITH hits AS (
        SELECT a.community_id AS cid, 'alias'::TEXT AS via, a.rank::INTEGER AS ord
        FROM search_alias a WHERE text_matches_keyword(v_q, a.alias)
        UNION ALL
        SELECT c.community_id, 'name', 10 FROM community c
        WHERE normalize_search_term(c.name) = v_q OR c.slug = slugify_text(p_query)
        UNION ALL
        SELECT c.community_id, 'name', 11 FROM community c
        WHERE position(v_q IN normalize_search_term(c.name)) > 0
        UNION ALL
        SELECT c.community_id, 'description', 20 FROM community c
        WHERE c.search_vector @@ websearch_to_tsquery('simple', p_query)
    ), best AS (
        SELECT DISTINCT ON (h.cid) h.cid, h.via, h.ord
        FROM hits h ORDER BY h.cid, h.ord
    )
    SELECT c.community_id, c.slug, c.name, c.description, c.category, c.name_color,
           (SELECT count(*) FROM community_member m
            JOIN app_user u ON u.user_id = m.user_id
            WHERE m.community_id = c.community_id AND m.left_at IS NULL
              AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL),
           EXISTS (SELECT 1 FROM community_member m
                   WHERE m.community_id = c.community_id
                     AND m.user_id = p_viewer_id AND m.left_at IS NULL),
           b.via
    FROM best b JOIN community c ON c.community_id = b.cid
    WHERE c.is_active
    ORDER BY b.ord, c.name
    LIMIT p_limit;
END;
$$;

CREATE OR REPLACE FUNCTION add_search_alias(
    p_admin_user_id BIGINT, p_alias TEXT, p_community_id BIGINT, p_rank INTEGER DEFAULT 1
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_alias TEXT := normalize_search_term(p_alias);
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF length(v_alias) < 2 OR length(v_alias) > 80 THEN
        RAISE EXCEPTION 'An alias must contain 2 to 80 characters';
    END IF;
    IF p_rank NOT BETWEEN 1 AND 9 THEN
        RAISE EXCEPTION 'Rank must be 1 to 9';
    END IF;
    PERFORM 1 FROM community WHERE community_id = p_community_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Community not found';
    END IF;
    INSERT INTO search_alias(alias, community_id, rank)
    VALUES (v_alias, p_community_id, p_rank)
    ON CONFLICT (alias, community_id) DO UPDATE SET rank = EXCLUDED.rank;
    RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION remove_search_alias(
    p_admin_user_id BIGINT, p_alias TEXT, p_community_id BIGINT DEFAULT NULL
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
    DELETE FROM search_alias
    WHERE alias = normalize_search_term(p_alias)
      AND (p_community_id IS NULL OR community_id = p_community_id);
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION get_search_aliases(p_admin_user_id BIGINT)
RETURNS TABLE(alias VARCHAR, community_id BIGINT, community_name VARCHAR, rank SMALLINT)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    RETURN QUERY
    SELECT a.alias, a.community_id, c.name, a.rank
    FROM search_alias a JOIN community c ON c.community_id = a.community_id
    ORDER BY a.alias, a.rank;
END;
$$;

-- ============================================================
-- 11. Desk settings, relationship lock, close friends
-- ============================================================

DROP FUNCTION IF EXISTS get_user_settings(BIGINT);
CREATE OR REPLACE FUNCTION get_user_settings(p_user_id BIGINT)
RETURNS TABLE(
    user_id BIGINT, relationship_status VARCHAR, relationship_changed_at TIMESTAMPTZ,
    ui_mode VARCHAR, language VARCHAR, last_community_id BIGINT,
    last_lens_ids BIGINT[], desk_layout JSONB, feed_community_ids BIGINT[]
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT u.user_id,
           COALESCE(s.relationship_status, 'none')::VARCHAR,
           s.relationship_changed_at,
           COALESCE(s.ui_mode, 'standard_desk')::VARCHAR,
           COALESCE(s.language, 'en')::VARCHAR,
           s.last_community_id,
           COALESCE(s.last_lens_ids, ARRAY[]::BIGINT[]),
           COALESCE(s.desk_layout, '{}'::JSONB),
           COALESCE((SELECT array_agg(f.community_id ORDER BY f.community_id)
                     FROM user_feed_community f WHERE f.user_id = u.user_id),
                    ARRAY[]::BIGINT[])
    FROM app_user u
    LEFT JOIN user_settings s ON s.user_id = u.user_id
    WHERE u.user_id = p_user_id;
END;
$$;

-- NULL leaves a setting unchanged. ui_mode is one of custom_desk,
-- standard_desk, custom_plain, standard_plain. desk_layout is any JSON
-- object up to 64 KB (where the notes sit, which panels are open...).
DROP FUNCTION IF EXISTS update_user_settings(BIGINT, TEXT, TEXT, JSONB);
CREATE OR REPLACE FUNCTION update_user_settings(
    p_user_id BIGINT,
    p_ui_mode TEXT DEFAULT NULL,
    p_language TEXT DEFAULT NULL,
    p_desk_layout JSONB DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_lang TEXT := lower(trim(p_language));
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to do this';
    END IF;
    IF p_ui_mode IS NOT NULL
       AND p_ui_mode NOT IN ('custom_desk','standard_desk','custom_plain','standard_plain') THEN
        RAISE EXCEPTION 'Unknown UI mode';
    END IF;
    IF v_lang IS NOT NULL AND v_lang !~ '^[a-z]{2,3}(-[a-z0-9]{2,8})?$' THEN
        RAISE EXCEPTION 'Use a language code such as en, es or pt-br';
    END IF;
    IF p_desk_layout IS NOT NULL AND jsonb_typeof(p_desk_layout) <> 'object' THEN
        RAISE EXCEPTION 'The desk layout must be a JSON object';
    END IF;
    IF p_desk_layout IS NOT NULL AND octet_length(p_desk_layout::TEXT) > 65536 THEN
        RAISE EXCEPTION 'The desk layout is too large (64 KB maximum)';
    END IF;

    INSERT INTO user_settings(user_id) VALUES (p_user_id) ON CONFLICT DO NOTHING;
    UPDATE user_settings
    SET ui_mode = COALESCE(p_ui_mode, ui_mode),
        language = COALESCE(v_lang, language),
        desk_layout = COALESCE(p_desk_layout, desk_layout),
        updated_at = CURRENT_TIMESTAMP
    WHERE user_id = p_user_id;
    RETURN TRUE;
END;
$$;

-- 'none', 'dating' or 'married'. dating / married lock LoveNotes to the
-- person's close friends. The status and the time it changed are visible on
-- the profile; changing it back to 'none' opens LoveNotes again.
CREATE OR REPLACE FUNCTION set_relationship_status(p_user_id BIGINT, p_status TEXT)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_status TEXT := lower(trim(COALESCE(p_status, '')));
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to do this';
    END IF;
    IF v_status NOT IN ('none', 'dating', 'married') THEN
        RAISE EXCEPTION 'Status must be none, dating or married';
    END IF;
    INSERT INTO user_settings(user_id) VALUES (p_user_id) ON CONFLICT DO NOTHING;
    UPDATE user_settings
    SET relationship_status = v_status,
        relationship_changed_at = CURRENT_TIMESTAMP,
        updated_at = CURRENT_TIMESTAMP
    WHERE user_id = p_user_id AND relationship_status <> v_status;
    RETURN v_status;
END;
$$;

CREATE OR REPLACE FUNCTION add_close_friend(p_owner_id BIGINT, p_friend_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_new BOOLEAN;
BEGIN
    IF p_owner_id = p_friend_id THEN
        RAISE EXCEPTION 'You cannot add yourself';
    END IF;
    IF NOT is_active_user(p_owner_id) OR NOT is_active_user(p_friend_id) THEN
        RAISE EXCEPTION 'User not found';
    END IF;
    IF is_blocked_between(p_owner_id, p_friend_id) THEN
        RAISE EXCEPTION 'User not found';
    END IF;
    INSERT INTO close_friend(owner_id, friend_id) VALUES (p_owner_id, p_friend_id)
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_new = ROW_COUNT;
    RETURN v_new;
END;
$$;

CREATE OR REPLACE FUNCTION remove_close_friend(p_owner_id BIGINT, p_friend_id BIGINT)
RETURNS BOOLEAN
LANGUAGE SQL
AS $$
    WITH d AS (
        DELETE FROM close_friend WHERE owner_id = p_owner_id AND friend_id = p_friend_id
        RETURNING 1)
    SELECT EXISTS (SELECT 1 FROM d);
$$;

CREATE OR REPLACE FUNCTION is_close_friend(p_owner_id BIGINT, p_friend_id BIGINT)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (SELECT 1 FROM close_friend
                   WHERE owner_id = p_owner_id AND friend_id = p_friend_id);
$$;

CREATE OR REPLACE FUNCTION get_close_friends(p_owner_id BIGINT)
RETURNS TABLE(user_id BIGINT, username VARCHAR, display_name VARCHAR,
              avatar_url TEXT, added_at TIMESTAMPTZ)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT u.user_id, u.username, u.display_name, u.avatar_url, f.created_at
    FROM close_friend f JOIN app_user u ON u.user_id = f.friend_id
    WHERE f.owner_id = p_owner_id
      AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL
      AND NOT is_blocked_between(p_owner_id, u.user_id)
    ORDER BY f.created_at DESC, u.user_id;
END;
$$;

-- What the Desk of another person shows to the viewer: the relationship
-- status, whether this viewer may leave a LoveNote (and if not, why), the
-- color they currently wear, and their communities (hidden for private
-- accounts the viewer does not follow).
CREATE OR REPLACE FUNCTION get_desk_profile(
    p_user_id BIGINT,
    p_viewer_id BIGINT DEFAULT NULL
)
RETURNS TABLE(
    user_id BIGINT, relationship_status VARCHAR, relationship_changed_at TIMESTAMPTZ,
    lovenote_status TEXT, active_color_community_id BIGINT,
    active_color_community_name VARCHAR, active_name_color VARCHAR,
    communities TEXT[]
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_viewer_id IS NOT NULL AND is_blocked_between(p_user_id, p_viewer_id) THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT u.user_id,
           COALESCE(s.relationship_status, 'none')::VARCHAR,
           s.relationship_changed_at,
           CASE WHEN p_viewer_id IS NULL THEN 'login_required'
                ELSE lovenote_check(p_viewer_id, u.user_id) END,
           n.community_id, c.name, c.name_color,
           CASE WHEN can_view_user_lists(u.user_id, p_viewer_id)
                THEN COALESCE((SELECT array_agg(cc.name::TEXT ORDER BY cc.name)
                               FROM community_member m
                               JOIN community cc ON cc.community_id = m.community_id
                               WHERE m.user_id = u.user_id AND m.left_at IS NULL),
                              ARRAY[]::TEXT[])
                ELSE ARRAY[]::TEXT[] END
    FROM app_user u
    LEFT JOIN user_settings s ON s.user_id = u.user_id
    LEFT JOIN user_name_color n ON n.user_id = u.user_id
         AND get_active_name_color(u.user_id, n.community_id) IS NOT NULL
    LEFT JOIN community c ON c.community_id = n.community_id
    WHERE u.user_id = p_user_id
      AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL;
END;
$$;

-- ============================================================
-- 12. Chat rooms
-- ============================================================
-- The database stores the history; live delivery (WebSockets) is the
-- Worker's job. Everyone can READ every room. Writing:
--   public chat       any active user
--   community chat    members, and (setting chat_requires_name_color) only
--                     with that community's name color switched on
--   MonoQuestion room same as community chat
--   TheTalk room      only that month's TheTalk winner (and admins)

-- 'ok', or why the user cannot write: inactive, no_room, not_member,
-- needs_name_color, not_thetalk_winner.
CREATE OR REPLACE FUNCTION can_send_chat(p_user_id BIGINT, p_room_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_room chat_room%ROWTYPE;
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RETURN 'inactive';
    END IF;
    SELECT * INTO v_room FROM chat_room WHERE room_id = p_room_id;
    IF NOT FOUND THEN
        RETURN 'no_room';
    END IF;
    IF v_room.kind = 'public' OR is_admin(p_user_id) THEN
        RETURN 'ok';
    END IF;
    IF v_room.kind = 'thetalk' THEN
        IF EXISTS (SELECT 1 FROM thetalk_winner w
                   WHERE w.month_start = v_room.month_start
                     AND w.community_id = v_room.community_id
                     AND w.user_id = p_user_id) THEN
            RETURN 'ok';
        END IF;
        RETURN 'not_thetalk_winner';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM community_member m
                   WHERE m.user_id = p_user_id AND m.community_id = v_room.community_id
                     AND m.left_at IS NULL) THEN
        RETURN 'not_member';
    END IF;
    IF notenet_setting_bool('chat_requires_name_color', TRUE)
       AND get_active_name_color(p_user_id, v_room.community_id) IS NULL THEN
        RETURN 'needs_name_color';
    END IF;
    RETURN 'ok';
END;
$$;

-- Makes sure this month's MonoQuestion discussion room exists.
CREATE OR REPLACE FUNCTION ensure_monoquestion_room(p_community_id BIGINT, p_month DATE DEFAULT NULL)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_month DATE := COALESCE(p_month, current_month_start());
    v_id BIGINT;
    v_name TEXT;
BEGIN
    SELECT room_id INTO v_id FROM chat_room
    WHERE kind = 'monoquestion' AND community_id = p_community_id AND month_start = v_month;
    IF FOUND THEN
        RETURN v_id;
    END IF;
    SELECT c.name || ' - MonoQuestion ' || to_char(v_month, 'YYYY-MM') INTO v_name
    FROM community c WHERE c.community_id = p_community_id;
    IF v_name IS NULL THEN
        RAISE EXCEPTION 'Community not found';
    END IF;
    INSERT INTO chat_room(kind, community_id, month_start, name)
    VALUES ('monoquestion', p_community_id, v_month, left(v_name, 100))
    ON CONFLICT DO NOTHING;
    SELECT room_id INTO v_id FROM chat_room
    WHERE kind = 'monoquestion' AND community_id = p_community_id AND month_start = v_month;
    RETURN v_id;
END;
$$;

-- The rooms to show for a community (plus the public room), with what the
-- viewer is allowed to do in each.
CREATE OR REPLACE FUNCTION get_community_rooms(
    p_community_id BIGINT,
    p_viewer_id BIGINT DEFAULT NULL
)
RETURNS TABLE(
    room_id BIGINT, kind VARCHAR, name VARCHAR, month_start DATE,
    can_send BOOLEAN, send_status TEXT
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    PERFORM ensure_monoquestion_room(p_community_id);
    RETURN QUERY
    SELECT r.room_id, r.kind, r.name, r.month_start,
           CASE WHEN p_viewer_id IS NULL THEN FALSE
                ELSE can_send_chat(p_viewer_id, r.room_id) = 'ok' END,
           CASE WHEN p_viewer_id IS NULL THEN 'login_required'
                ELSE can_send_chat(p_viewer_id, r.room_id) END
    FROM chat_room r
    WHERE (r.community_id = p_community_id
           AND (r.kind = 'community'
                OR (r.kind IN ('monoquestion', 'thetalk')
                    AND r.month_start >= current_month_start() - INTERVAL '1 month')))
       OR r.kind = 'public'
    ORDER BY CASE r.kind WHEN 'community' THEN 1 WHEN 'monoquestion' THEN 2
                         WHEN 'thetalk' THEN 3 ELSE 4 END,
             r.month_start DESC NULLS LAST;
END;
$$;

CREATE OR REPLACE FUNCTION get_chat_messages(
    p_room_id BIGINT,
    p_viewer_id BIGINT DEFAULT NULL,
    p_before_message_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 50
)
RETURNS TABLE(
    message_id BIGINT, user_id BIGINT, username VARCHAR, display_name VARCHAR,
    avatar_url TEXT, content VARCHAR, name_color VARCHAR, shared_post_id BIGINT,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 200 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT m.message_id, m.user_id, u.username, u.display_name, u.avatar_url,
           m.content, m.name_color,
           CASE WHEN m.shared_post_id IS NOT NULL
                     AND can_view_post(m.shared_post_id, p_viewer_id)
                THEN m.shared_post_id END,
           m.created_at
    FROM chat_message m
    JOIN app_user u ON u.user_id = m.user_id
    WHERE m.room_id = p_room_id
      AND m.deleted_at IS NULL AND m.moderation_hidden_at IS NULL
      AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL
      AND (p_before_message_id IS NULL OR m.message_id < p_before_message_id)
      AND (p_viewer_id IS NULL
           OR (NOT is_blocked_between(p_viewer_id, m.user_id)
               AND NOT EXISTS (SELECT 1 FROM mute mu
                               WHERE mu.muter_id = p_viewer_id AND mu.muted_id = m.user_id)))
    ORDER BY m.message_id DESC
    LIMIT p_limit;
END;
$$;

CREATE OR REPLACE FUNCTION send_chat_message(
    p_user_id BIGINT,
    p_room_id BIGINT,
    p_content TEXT,
    p_shared_post_id BIGINT DEFAULT NULL
)
RETURNS TABLE(message_id BIGINT, created_at TIMESTAMPTZ, name_color VARCHAR)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_status TEXT := can_send_chat(p_user_id, p_room_id);
    v_comm BIGINT;
    v_color VARCHAR;
    v_id BIGINT;
    v_at TIMESTAMPTZ;
    v_text TEXT := trim(COALESCE(p_content, ''));
BEGIN
    IF v_status <> 'ok' THEN
        RAISE EXCEPTION '%', CASE v_status
            WHEN 'not_member' THEN 'Join this community to talk in its chat'
            WHEN 'needs_name_color' THEN 'Turn on this community''s name color to talk in its chat'
            WHEN 'not_thetalk_winner' THEN 'Only this month''s TheTalk winner can speak here'
            WHEN 'no_room' THEN 'Chat room not found'
            ELSE 'You are not allowed to send messages' END;
    END IF;
    IF length(v_text) < 1 OR length(v_text) > 500 THEN
        RAISE EXCEPTION 'A message must contain 1 to 500 characters';
    END IF;
    IF (SELECT count(*) FROM chat_message x
        WHERE x.user_id = p_user_id AND x.created_at > CURRENT_TIMESTAMP - INTERVAL '1 minute')
           >= notenet_setting_int('chat_rate_limit_per_minute', 15) THEN
        RAISE EXCEPTION 'You are sending messages too quickly';
    END IF;
    IF p_shared_post_id IS NOT NULL AND NOT can_view_post(p_shared_post_id, p_user_id) THEN
        RAISE EXCEPTION 'Post not found';
    END IF;

    SELECT r.community_id INTO v_comm FROM chat_room r WHERE r.room_id = p_room_id;
    IF v_comm IS NOT NULL THEN
        v_color := get_active_name_color(p_user_id, v_comm);
    END IF;

    INSERT INTO chat_message(room_id, user_id, content, name_color, shared_post_id)
    VALUES (p_room_id, p_user_id, v_text, v_color, p_shared_post_id)
    RETURNING chat_message.message_id, chat_message.created_at INTO v_id, v_at;

    RETURN QUERY SELECT v_id, v_at, v_color;
END;
$$;

CREATE OR REPLACE FUNCTION delete_chat_message(p_message_id BIGINT, p_user_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE chat_message
    SET deleted_at = CURRENT_TIMESTAMP
    WHERE message_id = p_message_id AND user_id = p_user_id AND deleted_at IS NULL;
    RETURN FOUND;
END;
$$;

-- ============================================================
-- 13. MonoQuestion and Monoplace
-- ============================================================

CREATE OR REPLACE FUNCTION set_mono_question(
    p_admin_user_id BIGINT, p_month DATE, p_question TEXT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_month DATE := date_trunc('month', p_month)::DATE;
    v_text TEXT := trim(COALESCE(p_question, ''));
    v_id BIGINT;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF v_month IS NULL THEN
        RAISE EXCEPTION 'A month is required';
    END IF;
    IF length(v_text) < 5 OR length(v_text) > 500 THEN
        RAISE EXCEPTION 'The question must contain 5 to 500 characters';
    END IF;
    INSERT INTO mono_question(month_start, question_text, created_by)
    VALUES (v_month, v_text, p_admin_user_id)
    ON CONFLICT (month_start) DO UPDATE SET question_text = EXCLUDED.question_text
    RETURNING question_id INTO v_id;
    RETURN v_id;
END;
$$;

-- The question for a month, or (no month given) the latest one that has
-- started. is_current is FALSE when the question shown is from an earlier
-- month because the new one has not been written yet.
CREATE OR REPLACE FUNCTION get_mono_question(p_month DATE DEFAULT NULL)
RETURNS TABLE(question_id BIGINT, month_start DATE, question_text VARCHAR, is_current BOOLEAN)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_month IS NOT NULL THEN
        RETURN QUERY
        SELECT q.question_id, q.month_start, q.question_text,
               q.month_start = current_month_start()
        FROM mono_question q WHERE q.month_start = date_trunc('month', p_month)::DATE;
    ELSE
        RETURN QUERY
        SELECT q.question_id, q.month_start, q.question_text,
               q.month_start = current_month_start()
        FROM mono_question q
        WHERE q.month_start <= current_month_start()
        ORDER BY q.month_start DESC LIMIT 1;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION get_mono_question_history(p_limit INTEGER DEFAULT 12)
RETURNS TABLE(question_id BIGINT, month_start DATE, question_text VARCHAR)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 100 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT q.question_id, q.month_start, q.question_text
    FROM mono_question q
    WHERE q.month_start <= current_month_start()
    ORDER BY q.month_start DESC LIMIT p_limit;
END;
$$;

-- Monoplace: 18+ only, no word filter (admins and reports still moderate).
-- One answer per person per question; sending again edits it.
CREATE OR REPLACE FUNCTION submit_monoplace_answer(
    p_user_id BIGINT, p_question_id BIGINT, p_content TEXT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_text TEXT := trim(COALESCE(p_content, ''));
    v_latest BIGINT;
    v_id BIGINT;
BEGIN
    IF NOT is_active_user(p_user_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to do this';
    END IF;
    IF NOT is_adult_user(p_user_id) THEN
        RAISE EXCEPTION 'Monoplace is for users 18 and older';
    END IF;
    IF length(v_text) < 1 OR length(v_text) > 2000 THEN
        RAISE EXCEPTION 'An answer must contain 1 to 2000 characters';
    END IF;
    SELECT q.question_id INTO v_latest FROM mono_question q
    WHERE q.month_start <= current_month_start()
    ORDER BY q.month_start DESC LIMIT 1;
    IF v_latest IS DISTINCT FROM p_question_id THEN
        RAISE EXCEPTION 'Only the current MonoQuestion can be answered';
    END IF;

    INSERT INTO monoplace_answer(question_id, user_id, content)
    VALUES (p_question_id, p_user_id, v_text)
    ON CONFLICT (question_id, user_id) DO UPDATE
        SET content = EXCLUDED.content,
            edited_at = CURRENT_TIMESTAMP,
            deleted_at = CASE WHEN monoplace_answer.moderation_hidden_at IS NULL
                              THEN NULL ELSE monoplace_answer.deleted_at END
        WHERE monoplace_answer.moderation_hidden_at IS NULL
    RETURNING answer_id INTO v_id;
    IF v_id IS NULL THEN
        RAISE EXCEPTION 'A moderator removed your answer to this question';
    END IF;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION get_monoplace_answers(
    p_question_id BIGINT,
    p_viewer_id BIGINT,
    p_limit INTEGER DEFAULT 30,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    answer_id BIGINT, user_id BIGINT, username VARCHAR, display_name VARCHAR,
    avatar_url TEXT, content VARCHAR, created_at TIMESTAMPTZ, edited_at TIMESTAMPTZ,
    is_mine BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 100 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF NOT is_adult_user(p_viewer_id) THEN
        RAISE EXCEPTION 'Monoplace is for users 18 and older';
    END IF;
    RETURN QUERY
    SELECT a.answer_id, a.user_id, u.username, u.display_name, u.avatar_url,
           a.content, a.created_at, a.edited_at, a.user_id = p_viewer_id
    FROM monoplace_answer a JOIN app_user u ON u.user_id = a.user_id
    WHERE a.question_id = p_question_id
      AND a.deleted_at IS NULL AND a.moderation_hidden_at IS NULL
      AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL
      AND NOT is_blocked_between(p_viewer_id, a.user_id)
      AND NOT EXISTS (SELECT 1 FROM mute m
                      WHERE m.muter_id = p_viewer_id AND m.muted_id = a.user_id)
    ORDER BY a.created_at DESC, a.answer_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

CREATE OR REPLACE FUNCTION delete_monoplace_answer(p_answer_id BIGINT, p_user_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE monoplace_answer SET deleted_at = CURRENT_TIMESTAMP
    WHERE answer_id = p_answer_id AND user_id = p_user_id AND deleted_at IS NULL;
    RETURN FOUND;
END;
$$;

-- ============================================================
-- 14. TheTalk
-- ============================================================
-- One vote per account per month (it can be changed until the month is
-- closed for that community). The voter and the candidate must both have
-- been members of the community for at least a week.

CREATE OR REPLACE FUNCTION cast_thetalk_vote(
    p_voter_id BIGINT, p_community_id BIGINT, p_candidate_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_month DATE := current_month_start();
    v_min INTERVAL := make_interval(days => notenet_setting_int('thetalk_min_member_days', 7));
BEGIN
    IF NOT is_active_user(p_voter_id) OR NOT is_active_user(p_candidate_id) THEN
        RAISE EXCEPTION 'User not found';
    END IF;
    IF p_voter_id = p_candidate_id THEN
        RAISE EXCEPTION 'You cannot vote for yourself';
    END IF;
    IF is_blocked_between(p_voter_id, p_candidate_id) THEN
        RAISE EXCEPTION 'User not found';
    END IF;
    PERFORM 1 FROM community WHERE community_id = p_community_id AND is_active;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Community not found';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM community_member m
                   WHERE m.user_id = p_voter_id AND m.community_id = p_community_id
                     AND m.left_at IS NULL AND m.joined_at <= CURRENT_TIMESTAMP - v_min) THEN
        RAISE EXCEPTION 'You need to be a member of this community for at least a week to vote';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM community_member m
                   WHERE m.user_id = p_candidate_id AND m.community_id = p_community_id
                     AND m.left_at IS NULL AND m.joined_at <= CURRENT_TIMESTAMP - v_min) THEN
        RAISE EXCEPTION 'That person has not been a member of this community for a week yet';
    END IF;
    IF EXISTS (SELECT 1 FROM thetalk_winner w
               WHERE w.month_start = v_month AND w.community_id = p_community_id) THEN
        RAISE EXCEPTION 'Voting for this month is closed in this community';
    END IF;

    INSERT INTO thetalk_vote(month_start, voter_id, candidate_id, community_id)
    VALUES (v_month, p_voter_id, p_candidate_id, p_community_id)
    ON CONFLICT (month_start, voter_id) DO UPDATE
        SET candidate_id = EXCLUDED.candidate_id,
            community_id = EXCLUDED.community_id,
            created_at = CURRENT_TIMESTAMP;
    RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION retract_thetalk_vote(p_voter_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM thetalk_vote v
    WHERE v.voter_id = p_voter_id AND v.month_start = current_month_start()
      AND NOT EXISTS (SELECT 1 FROM thetalk_winner w
                      WHERE w.month_start = v.month_start AND w.community_id = v.community_id);
    RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION get_my_thetalk_vote(p_voter_id BIGINT, p_month DATE DEFAULT NULL)
RETURNS TABLE(community_id BIGINT, candidate_id BIGINT, candidate_username VARCHAR,
              voted_at TIMESTAMPTZ)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT v.community_id, v.candidate_id, u.username, v.created_at
    FROM thetalk_vote v JOIN app_user u ON u.user_id = v.candidate_id
    WHERE v.voter_id = p_voter_id
      AND v.month_start = COALESCE(date_trunc('month', p_month)::DATE, current_month_start());
END;
$$;

-- Standing of the candidates in one community. Only votes that still count
-- are counted: the voter and the candidate must still be active members.
-- Ties are broken by the longer membership, then by the lower user id.
CREATE OR REPLACE FUNCTION get_thetalk_standings(
    p_community_id BIGINT,
    p_month DATE DEFAULT NULL,
    p_limit INTEGER DEFAULT 10
)
RETURNS TABLE(
    rank BIGINT, user_id BIGINT, username VARCHAR, display_name VARCHAR,
    avatar_url TEXT, votes BIGINT
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_month DATE := COALESCE(date_trunc('month', p_month)::DATE, current_month_start());
BEGIN
    IF p_limit < 1 OR p_limit > 100 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT row_number() OVER (ORDER BY t.votes DESC, t.joined_at, t.candidate_id),
           t.candidate_id, u.username, u.display_name, u.avatar_url, t.votes
    FROM (
        SELECT v.candidate_id, count(*) AS votes, min(cm.joined_at) AS joined_at
        FROM thetalk_vote v
        JOIN community_member cm ON cm.user_id = v.candidate_id
             AND cm.community_id = v.community_id AND cm.left_at IS NULL
        JOIN community_member vm ON vm.user_id = v.voter_id
             AND vm.community_id = v.community_id AND vm.left_at IS NULL
        JOIN app_user va ON va.user_id = v.voter_id
             AND va.is_suspended = FALSE AND va.account_deleted_at IS NULL
        WHERE v.month_start = v_month AND v.community_id = p_community_id
        GROUP BY v.candidate_id
    ) t
    JOIN app_user u ON u.user_id = t.candidate_id
         AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL
    ORDER BY 1
    LIMIT p_limit;
END;
$$;

-- Closes the vote for a month and records one winner per community. With no
-- arguments it closes LAST month for every community (safe to run daily:
-- communities that already have a winner are skipped). Returns the number
-- of winners recorded.
CREATE OR REPLACE FUNCTION finalize_thetalk(
    p_month DATE DEFAULT NULL,
    p_community_id BIGINT DEFAULT NULL,
    p_force BOOLEAN DEFAULT FALSE
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_month DATE := COALESCE(date_trunc('month', p_month)::DATE,
                             (current_month_start() - INTERVAL '1 month')::DATE);
    v_c BIGINT;
    v_win BIGINT;
    v_votes BIGINT;
    v_count INTEGER := 0;
    v_name TEXT;
BEGIN
    IF v_month >= current_month_start() AND NOT COALESCE(p_force, FALSE) THEN
        RAISE EXCEPTION 'That month has not ended yet';
    END IF;
    FOR v_c IN
        SELECT DISTINCT v.community_id FROM thetalk_vote v
        WHERE v.month_start = v_month
          AND (p_community_id IS NULL OR v.community_id = p_community_id)
          AND NOT EXISTS (SELECT 1 FROM thetalk_winner w
                          WHERE w.month_start = v_month AND w.community_id = v.community_id)
        ORDER BY 1
    LOOP
        SELECT s.user_id, s.votes INTO v_win, v_votes
        FROM get_thetalk_standings(v_c, v_month, 1) s;
        IF v_win IS NULL THEN
            CONTINUE;
        END IF;
        INSERT INTO thetalk_winner(month_start, community_id, user_id, votes)
        VALUES (v_month, v_c, v_win, v_votes)
        ON CONFLICT DO NOTHING;

        SELECT c.name || ' - TheTalk ' || to_char(v_month, 'YYYY-MM') INTO v_name
        FROM community c WHERE c.community_id = v_c;
        INSERT INTO chat_room(kind, community_id, month_start, name)
        VALUES ('thetalk', v_c, v_month, left(v_name, 100))
        ON CONFLICT DO NOTHING;

        BEGIN
            INSERT INTO notification(recipient_user_id, actor_user_id, notification_type)
            VALUES (v_win, NULL, 'thetalk_winner');
        EXCEPTION WHEN not_null_violation THEN
            -- the base schema requires an actor: use the winner themselves
            BEGIN
                INSERT INTO notification(recipient_user_id, actor_user_id, notification_type)
                VALUES (v_win, v_win, 'thetalk_winner');
            EXCEPTION WHEN OTHERS THEN
                RAISE NOTICE 'TheTalk winner notification skipped: %', SQLERRM;
            END;
        WHEN OTHERS THEN
            RAISE NOTICE 'TheTalk winner notification skipped: %', SQLERRM;
        END;
        v_count := v_count + 1;
    END LOOP;
    RETURN v_count;
END;
$$;

-- Admin version: may close the current month early.
CREATE OR REPLACE FUNCTION admin_finalize_thetalk(
    p_admin_user_id BIGINT, p_month DATE DEFAULT NULL, p_community_id BIGINT DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    RETURN finalize_thetalk(COALESCE(p_month, current_month_start()), p_community_id, TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION get_thetalk_winners(p_month DATE DEFAULT NULL)
RETURNS TABLE(
    month_start DATE, community_id BIGINT, community_name VARCHAR, name_color VARCHAR,
    user_id BIGINT, username VARCHAR, display_name VARCHAR, avatar_url TEXT,
    votes INTEGER, room_id BIGINT
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    RETURN QUERY
    SELECT w.month_start, w.community_id, c.name, c.name_color, w.user_id,
           u.username, u.display_name, u.avatar_url, w.votes,
           (SELECT r.room_id FROM chat_room r
            WHERE r.kind = 'thetalk' AND r.community_id = w.community_id
              AND r.month_start = w.month_start)
    FROM thetalk_winner w
    JOIN community c ON c.community_id = w.community_id
    JOIN app_user u ON u.user_id = w.user_id
    WHERE w.month_start = COALESCE(date_trunc('month', p_month)::DATE,
                                   (SELECT max(x.month_start) FROM thetalk_winner x))
    ORDER BY c.name;
END;
$$;

-- ============================================================
-- 15. LoveNote
-- ============================================================
-- One heart per person per calendar month, on anyone's Desk, with a note.
-- It can be anonymous. It always opens a chat in which only the RECEIVER
-- may speak first. There is no switch to turn LoveNotes off; a person who
-- sets their status to dating or married limits them to their close
-- friends, and that status is visible on their profile.

-- 'ok' or the reason it cannot be sent: inactive, self, blocked, age_gap,
-- locked (receiver is dating/married and the sender is not a close friend),
-- already_sent (this month's heart is used).
CREATE OR REPLACE FUNCTION lovenote_check(p_sender_id BIGINT, p_receiver_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF p_sender_id IS NULL OR p_receiver_id IS NULL
       OR NOT is_active_user(p_sender_id) OR NOT is_active_user(p_receiver_id) THEN
        RETURN 'inactive';
    END IF;
    IF p_sender_id = p_receiver_id THEN
        RETURN 'self';
    END IF;
    IF is_blocked_between(p_sender_id, p_receiver_id) THEN
        RETURN 'blocked';
    END IF;
    IF is_adult_user(p_sender_id) <> is_adult_user(p_receiver_id) THEN
        RETURN 'age_gap';
    END IF;
    IF EXISTS (SELECT 1 FROM user_settings s
               WHERE s.user_id = p_receiver_id
                 AND s.relationship_status IN ('dating', 'married'))
       AND NOT is_close_friend(p_receiver_id, p_sender_id) THEN
        RETURN 'locked';
    END IF;
    IF EXISTS (SELECT 1 FROM lovenote l
               WHERE l.sender_id = p_sender_id AND l.month_start = current_month_start()) THEN
        RETURN 'already_sent';
    END IF;
    RETURN 'ok';
END;
$$;

CREATE OR REPLACE FUNCTION send_lovenote(
    p_sender_id BIGINT,
    p_receiver_id BIGINT,
    p_note TEXT,
    p_is_anonymous BOOLEAN DEFAULT FALSE
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_code TEXT := lovenote_check(p_sender_id, p_receiver_id);
    v_note TEXT := trim(COALESCE(p_note, ''));
    v_anon BOOLEAN := COALESCE(p_is_anonymous, FALSE);
    v_id BIGINT;
BEGIN
    IF v_code <> 'ok' THEN
        RAISE EXCEPTION '%', CASE v_code
            WHEN 'self' THEN 'You cannot send a LoveNote to yourself'
            WHEN 'age_gap' THEN 'LoveNotes cannot be sent between adults and minors'
            WHEN 'locked' THEN 'This person only accepts LoveNotes from their close friends'
            WHEN 'already_sent' THEN 'You have already used your LoveNote this month'
            ELSE 'This LoveNote cannot be sent' END;
    END IF;
    IF length(v_note) < 1 OR length(v_note) > 500 THEN
        RAISE EXCEPTION 'A note must contain 1 to 500 characters';
    END IF;
    IF EXISTS (SELECT 1 FROM check_text_for_keywords(v_note)) THEN
        RAISE EXCEPTION 'Your note contains a word that is not allowed';
    END IF;

    INSERT INTO lovenote(sender_id, receiver_id, note, is_anonymous, month_start)
    VALUES (p_sender_id, p_receiver_id, v_note, v_anon, current_month_start())
    RETURNING lovenote_id INTO v_id;

    -- Silent by default so the heart feels spontaneous on the Desk.
    IF notenet_setting_bool('lovenote_notifies', FALSE) THEN
        BEGIN
            INSERT INTO notification(recipient_user_id, actor_user_id, notification_type)
            VALUES (p_receiver_id, CASE WHEN v_anon THEN NULL ELSE p_sender_id END, 'lovenote');
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'LoveNote notification skipped: %', SQLERRM;
        END;
    END IF;
    RETURN v_id;
END;
$$;

-- For the Desk heart button: 'ok' or the reason code.
CREATE OR REPLACE FUNCTION can_send_lovenote(p_sender_id BIGINT, p_receiver_id BIGINT)
RETURNS TEXT
LANGUAGE SQL
STABLE
AS $$
    SELECT lovenote_check(p_sender_id, p_receiver_id);
$$;

-- LoveNotes the user received. The sender is NULL when the note is
-- anonymous. Notes from people the user later blocked are not listed.
CREATE OR REPLACE FUNCTION get_lovenotes_received(
    p_user_id BIGINT, p_limit INTEGER DEFAULT 30, p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    lovenote_id BIGINT, sender_id BIGINT, sender_username VARCHAR,
    sender_display_name VARCHAR, is_anonymous BOOLEAN, note VARCHAR,
    status VARCHAR, created_at TIMESTAMPTZ, you_have_replied BOOLEAN,
    message_count BIGINT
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
    SELECT l.lovenote_id,
           CASE WHEN l.is_anonymous THEN NULL ELSE l.sender_id END,
           CASE WHEN l.is_anonymous THEN NULL ELSE u.username END,
           CASE WHEN l.is_anonymous THEN NULL ELSE u.display_name END,
           l.is_anonymous, l.note, l.status, l.created_at,
           EXISTS (SELECT 1 FROM lovenote_message m
                   WHERE m.lovenote_id = l.lovenote_id AND m.author_id = p_user_id),
           (SELECT count(*) FROM lovenote_message m WHERE m.lovenote_id = l.lovenote_id)
    FROM lovenote l JOIN app_user u ON u.user_id = l.sender_id
    WHERE l.receiver_id = p_user_id AND l.status <> 'hidden'
      AND u.is_suspended = FALSE AND u.account_deleted_at IS NULL
      AND NOT is_blocked_between(p_user_id, l.sender_id)
    ORDER BY l.created_at DESC, l.lovenote_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

CREATE OR REPLACE FUNCTION get_lovenotes_sent(p_user_id BIGINT, p_limit INTEGER DEFAULT 12)
RETURNS TABLE(
    lovenote_id BIGINT, receiver_id BIGINT, receiver_username VARCHAR,
    is_anonymous BOOLEAN, note VARCHAR, status VARCHAR, created_at TIMESTAMPTZ,
    receiver_has_replied BOOLEAN
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF p_limit < 1 OR p_limit > 100 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT l.lovenote_id, l.receiver_id, u.username, l.is_anonymous, l.note,
           l.status, l.created_at,
           EXISTS (SELECT 1 FROM lovenote_message m
                   WHERE m.lovenote_id = l.lovenote_id AND m.author_id = l.receiver_id)
    FROM lovenote l JOIN app_user u ON u.user_id = l.receiver_id
    WHERE l.sender_id = p_user_id AND l.status <> 'hidden'
    ORDER BY l.created_at DESC, l.lovenote_id DESC
    LIMIT p_limit;
END;
$$;

-- The chat of a LoveNote, for its two people only. When the viewer is the
-- receiver of an anonymous note the sender's messages carry no name.
CREATE OR REPLACE FUNCTION get_lovenote_messages(p_lovenote_id BIGINT, p_user_id BIGINT)
RETURNS TABLE(
    message_id BIGINT, author_id BIGINT, author_username VARCHAR,
    from_me BOOLEAN, content VARCHAR, created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_l lovenote%ROWTYPE;
BEGIN
    SELECT * INTO v_l FROM lovenote WHERE lovenote_id = p_lovenote_id;
    IF NOT FOUND OR v_l.status = 'hidden'
       OR p_user_id NOT IN (v_l.sender_id, v_l.receiver_id) THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT m.message_id,
           CASE WHEN v_l.is_anonymous AND m.author_id = v_l.sender_id
                     AND p_user_id = v_l.receiver_id THEN NULL ELSE m.author_id END,
           CASE WHEN v_l.is_anonymous AND m.author_id = v_l.sender_id
                     AND p_user_id = v_l.receiver_id THEN NULL ELSE u.username END,
           m.author_id = p_user_id, m.content, m.created_at
    FROM lovenote_message m JOIN app_user u ON u.user_id = m.author_id
    WHERE m.lovenote_id = p_lovenote_id
    ORDER BY m.message_id;
END;
$$;

-- The receiver speaks first. After that both people can write until the
-- chat is closed.
CREATE OR REPLACE FUNCTION send_lovenote_message(
    p_lovenote_id BIGINT, p_user_id BIGINT, p_content TEXT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_l lovenote%ROWTYPE;
    v_text TEXT := trim(COALESCE(p_content, ''));
    v_id BIGINT;
BEGIN
    SELECT * INTO v_l FROM lovenote WHERE lovenote_id = p_lovenote_id;
    IF NOT FOUND OR v_l.status = 'hidden' OR p_user_id NOT IN (v_l.sender_id, v_l.receiver_id) THEN
        RAISE EXCEPTION 'LoveNote not found';
    END IF;
    IF v_l.status <> 'open' THEN
        RAISE EXCEPTION 'This chat is closed';
    END IF;
    IF NOT is_active_user(v_l.sender_id) OR NOT is_active_user(v_l.receiver_id)
       OR is_blocked_between(v_l.sender_id, v_l.receiver_id) THEN
        RAISE EXCEPTION 'This chat is closed';
    END IF;
    IF length(v_text) < 1 OR length(v_text) > 500 THEN
        RAISE EXCEPTION 'A message must contain 1 to 500 characters';
    END IF;
    IF EXISTS (SELECT 1 FROM check_text_for_keywords(v_text)) THEN
        RAISE EXCEPTION 'Your message contains a word that is not allowed';
    END IF;
    IF p_user_id = v_l.sender_id AND NOT EXISTS (
           SELECT 1 FROM lovenote_message m
           WHERE m.lovenote_id = p_lovenote_id AND m.author_id = v_l.receiver_id) THEN
        RAISE EXCEPTION 'Only the person who received the LoveNote can speak first';
    END IF;
    IF (SELECT count(*) FROM lovenote_message m
        WHERE m.author_id = p_user_id
          AND m.created_at > CURRENT_TIMESTAMP - INTERVAL '1 minute') >= 10 THEN
        RAISE EXCEPTION 'You are sending messages too quickly';
    END IF;

    INSERT INTO lovenote_message(lovenote_id, author_id, content)
    VALUES (p_lovenote_id, p_user_id, v_text)
    RETURNING message_id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION close_lovenote(p_lovenote_id BIGINT, p_user_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE lovenote SET status = 'closed'
    WHERE lovenote_id = p_lovenote_id AND status = 'open'
      AND p_user_id IN (sender_id, receiver_id);
    RETURN FOUND;
END;
$$;

-- The receiver blocks the sender without learning who it is (works for
-- anonymous notes too) and the chat is closed.
CREATE OR REPLACE FUNCTION block_lovenote_sender(p_lovenote_id BIGINT, p_receiver_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_sender BIGINT;
BEGIN
    SELECT l.sender_id INTO v_sender FROM lovenote l
    WHERE l.lovenote_id = p_lovenote_id AND l.receiver_id = p_receiver_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    PERFORM block_user(p_receiver_id, v_sender);
    UPDATE lovenote SET status = 'closed' WHERE lovenote_id = p_lovenote_id;
    RETURN TRUE;
END;
$$;

-- Admin only: who sent an anonymous LoveNote. Each lookup is logged.
CREATE OR REPLACE FUNCTION admin_get_lovenote_sender(
    p_admin_user_id BIGINT, p_lovenote_id BIGINT, p_reason TEXT
)
RETURNS TABLE(sender_id BIGINT, sender_username VARCHAR)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF length(trim(COALESCE(p_reason, ''))) < 5 THEN
        RAISE EXCEPTION 'A reason is required';
    END IF;
    INSERT INTO item_moderation_log(admin_user_id, target_type, target_id, action, reason)
    VALUES (p_admin_user_id, 'lovenote', p_lovenote_id, 'reveal_sender', trim(p_reason));
    RETURN QUERY
    SELECT l.sender_id, u.username
    FROM lovenote l JOIN app_user u ON u.user_id = l.sender_id
    WHERE l.lovenote_id = p_lovenote_id;
END;
$$;

-- ============================================================
-- 16. Translation cache (the Worker does the translating)
-- ============================================================
-- Flow in the Worker:
--   1. get_translation_source(type, id, lang)  -> text + cached translation
--   2. if translated_text is NULL and translation_budget_left() > 0:
--      translate, then store_translation(...) and record_translation_usage()
-- A cached translation is ignored (and replaced) when the original text
-- has been edited since.

-- The language of a post (from its language lens), or NULL.
CREATE OR REPLACE FUNCTION get_post_language(p_post_id BIGINT)
RETURNS VARCHAR
LANGUAGE SQL
STABLE
AS $$
    SELECT l.language_code
    FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
    WHERE pl.post_id = p_post_id AND l.kind = 'language'
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION translation_source_text(p_type TEXT, p_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_text TEXT;
BEGIN
    IF p_type = 'post' THEN
        SELECT content INTO v_text FROM post WHERE post_id = p_id AND deleted_at IS NULL;
    ELSIF p_type = 'comment' THEN
        SELECT content INTO v_text FROM comment WHERE comment_id = p_id AND deleted_at IS NULL;
    ELSIF p_type = 'chat_message' THEN
        SELECT content INTO v_text FROM chat_message
        WHERE message_id = p_id AND deleted_at IS NULL AND moderation_hidden_at IS NULL;
    ELSIF p_type = 'monoplace_answer' THEN
        SELECT content INTO v_text FROM monoplace_answer
        WHERE answer_id = p_id AND deleted_at IS NULL AND moderation_hidden_at IS NULL;
    ELSE
        RAISE EXCEPTION 'Unknown content type';
    END IF;
    RETURN v_text;
END;
$$;

CREATE OR REPLACE FUNCTION get_translation_source(
    p_type TEXT, p_id BIGINT, p_lang TEXT
)
RETURNS TABLE(source_text TEXT, source_hash TEXT, source_lang VARCHAR, translated_text TEXT)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_text TEXT := translation_source_text(p_type, p_id);
    v_lang TEXT := lower(trim(COALESCE(p_lang, '')));
BEGIN
    IF v_text IS NULL THEN
        RETURN;
    END IF;
    RETURN QUERY
    SELECT v_text, md5(v_text),
           CASE WHEN p_type = 'post' THEN get_post_language(p_id) END,
           (SELECT t.translated_text FROM translation_cache t
            WHERE t.content_type = p_type AND t.content_id = p_id
              AND t.lang = v_lang AND t.source_hash = md5(v_text));
END;
$$;

CREATE OR REPLACE FUNCTION store_translation(
    p_type TEXT, p_id BIGINT, p_lang TEXT, p_source_hash TEXT,
    p_translated TEXT, p_source_lang TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_text TEXT := translation_source_text(p_type, p_id);
    v_lang TEXT := lower(trim(COALESCE(p_lang, '')));
BEGIN
    IF v_text IS NULL OR md5(v_text) <> p_source_hash THEN
        RETURN FALSE;
    END IF;
    IF v_lang !~ '^[a-z]{2,3}(-[a-z0-9]{2,8})?$' THEN
        RAISE EXCEPTION 'Invalid language code';
    END IF;
    IF p_translated IS NULL OR length(trim(p_translated)) = 0 OR length(p_translated) > 8000 THEN
        RAISE EXCEPTION 'A translation must contain 1 to 8000 characters';
    END IF;
    INSERT INTO translation_cache(content_type, content_id, lang, source_hash,
                                  source_lang, translated_text)
    VALUES (p_type, p_id, v_lang, p_source_hash, lower(p_source_lang), p_translated)
    ON CONFLICT (content_type, content_id, lang) DO UPDATE
        SET source_hash = EXCLUDED.source_hash,
            source_lang = EXCLUDED.source_lang,
            translated_text = EXCLUDED.translated_text,
            created_at = CURRENT_TIMESTAMP;
    RETURN TRUE;
END;
$$;

-- Translations still allowed today (setting translation_daily_limit).
CREATE OR REPLACE FUNCTION translation_budget_left()
RETURNS INTEGER
LANGUAGE SQL
STABLE
AS $$
    SELECT GREATEST(
        notenet_setting_int('translation_daily_limit', 2500)
        - COALESCE((SELECT u.calls FROM translation_usage u
                    WHERE u.day = timezone('UTC', CURRENT_TIMESTAMP)::DATE), 0),
        0);
$$;

CREATE OR REPLACE FUNCTION record_translation_usage(p_chars INTEGER DEFAULT 0)
RETURNS INTEGER
LANGUAGE SQL
AS $$
    INSERT INTO translation_usage(day, calls, chars)
    VALUES (timezone('UTC', CURRENT_TIMESTAMP)::DATE, 1, GREATEST(COALESCE(p_chars, 0), 0))
    ON CONFLICT (day) DO UPDATE
        SET calls = translation_usage.calls + 1,
            chars = translation_usage.chars + GREATEST(COALESCE(p_chars, 0), 0)
    RETURNING calls;
$$;

-- ============================================================
-- 17. Reports and moderation for the new content types
-- ============================================================

-- Reasons: spam, harassment, hate_speech, violence, nudity, self_harm,
-- misinformation, impersonation, wrong_community, other.
CREATE OR REPLACE FUNCTION create_item_report(
    p_reporter_id BIGINT,
    p_target_type TEXT,
    p_target_id BIGINT,
    p_reason TEXT,
    p_details TEXT DEFAULT NULL,
    p_suggested_community_id BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_reason TEXT := lower(trim(COALESCE(p_reason, 'other')));
    v_id BIGINT;
    v_ok BOOLEAN := FALSE;
    v_comm BIGINT;
BEGIN
    IF NOT is_active_user(p_reporter_id) THEN
        RAISE EXCEPTION 'User does not exist or is not allowed to report';
    END IF;
    IF v_reason NOT IN ('spam','harassment','hate_speech','violence','nudity',
                        'self_harm','misinformation','impersonation','wrong_community','other') THEN
        v_reason := 'other';
    END IF;

    IF p_target_type = 'lens' THEN
        v_ok := EXISTS (SELECT 1 FROM lens WHERE lens_id = p_target_id AND status = 'active');
    ELSIF p_target_type = 'chat_message' THEN
        v_ok := EXISTS (SELECT 1 FROM chat_message
                        WHERE message_id = p_target_id AND deleted_at IS NULL
                          AND user_id <> p_reporter_id);
    ELSIF p_target_type = 'monoplace_answer' THEN
        v_ok := is_adult_user(p_reporter_id)
                AND EXISTS (SELECT 1 FROM monoplace_answer
                            WHERE answer_id = p_target_id AND deleted_at IS NULL
                              AND user_id <> p_reporter_id);
    ELSIF p_target_type = 'lovenote' THEN
        v_ok := EXISTS (SELECT 1 FROM lovenote
                        WHERE lovenote_id = p_target_id AND receiver_id = p_reporter_id);
    ELSIF p_target_type = 'wrong_community' THEN
        SELECT p.community_id INTO v_comm FROM post p
        WHERE p.post_id = p_target_id AND p.user_id <> p_reporter_id;
        v_ok := FOUND AND can_view_post(p_target_id, p_reporter_id);
        IF v_ok AND p_suggested_community_id IS NOT NULL THEN
            IF p_suggested_community_id IS NOT DISTINCT FROM v_comm
               OR NOT EXISTS (SELECT 1 FROM community
                              WHERE community_id = p_suggested_community_id AND is_active) THEN
                RAISE EXCEPTION 'Choose a different, existing community';
            END IF;
        END IF;
        v_reason := 'wrong_community';
    ELSE
        RAISE EXCEPTION 'Unknown report type';
    END IF;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'Nothing to report';
    END IF;

    INSERT INTO item_report(reporter_id, target_type, target_id, reason, details,
                            suggested_community_id)
    VALUES (p_reporter_id, p_target_type, p_target_id, v_reason,
            left(NULLIF(trim(COALESCE(p_details, '')), ''), 1000),
            CASE WHEN p_target_type = 'wrong_community' THEN p_suggested_community_id END)
    ON CONFLICT (reporter_id, target_type, target_id) WHERE status = 'pending' DO NOTHING
    RETURNING item_report_id INTO v_id;
    IF v_id IS NULL THEN
        SELECT r.item_report_id INTO v_id FROM item_report r
        WHERE r.reporter_id = p_reporter_id AND r.target_type = p_target_type
          AND r.target_id = p_target_id AND r.status = 'pending';
    END IF;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION report_wrong_community(
    p_reporter_id BIGINT, p_post_id BIGINT,
    p_suggested_community_id BIGINT DEFAULT NULL, p_details TEXT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE SQL
AS $$
    SELECT create_item_report(p_reporter_id, 'wrong_community', p_post_id,
                              'wrong_community', p_details, p_suggested_community_id);
$$;

CREATE OR REPLACE FUNCTION get_item_reports(
    p_admin_user_id BIGINT,
    p_status TEXT DEFAULT 'pending',
    p_target_type TEXT DEFAULT NULL,
    p_limit INTEGER DEFAULT 30,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    item_report_id BIGINT, target_type VARCHAR, target_id BIGINT, reason VARCHAR,
    details TEXT, suggested_community_id BIGINT, suggested_community_name VARCHAR,
    status VARCHAR, created_at TIMESTAMPTZ, reporter_id BIGINT,
    reporter_username VARCHAR, preview TEXT, reports_on_target BIGINT
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_limit < 1 OR p_limit > 200 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT r.item_report_id, r.target_type, r.target_id, r.reason, r.details,
           r.suggested_community_id, sc.name, r.status, r.created_at,
           r.reporter_id, ru.username,
           left(CASE r.target_type
                  WHEN 'lens' THEN (SELECT l.name FROM lens l WHERE l.lens_id = r.target_id)
                  WHEN 'chat_message' THEN (SELECT m.content FROM chat_message m
                                            WHERE m.message_id = r.target_id)
                  WHEN 'monoplace_answer' THEN (SELECT a.content FROM monoplace_answer a
                                                WHERE a.answer_id = r.target_id)
                  WHEN 'lovenote' THEN (SELECT n.note FROM lovenote n
                                        WHERE n.lovenote_id = r.target_id)
                  WHEN 'wrong_community' THEN (SELECT p.content FROM post p
                                               WHERE p.post_id = r.target_id)
                END, 200),
           (SELECT count(*) FROM item_report x
            WHERE x.target_type = r.target_type AND x.target_id = r.target_id
              AND x.status = 'pending')
    FROM item_report r
    JOIN app_user ru ON ru.user_id = r.reporter_id
    LEFT JOIN community sc ON sc.community_id = r.suggested_community_id
    WHERE (p_status IS NULL OR r.status = p_status)
      AND (p_target_type IS NULL OR r.target_type = p_target_type)
    ORDER BY r.created_at DESC, r.item_report_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- hide / restore / remove for lenses, chat messages, Monoplace answers and
-- LoveNotes. (Posts and comments keep using moderate_post / moderate_comment;
-- a wrong-community report is resolved with move_post_to_community.)
-- hide and remove close the open reports on the item as 'acted'.
CREATE OR REPLACE FUNCTION moderate_item(
    p_admin_user_id BIGINT,
    p_target_type TEXT,
    p_target_id BIGINT,
    p_action TEXT,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_action TEXT := lower(trim(COALESCE(p_action, '')));
    v_done BOOLEAN := FALSE;
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF v_action NOT IN ('hide', 'restore', 'remove') THEN
        RAISE EXCEPTION 'Action must be hide, restore or remove';
    END IF;
    IF v_action = 'remove' AND p_target_type NOT IN ('lens') THEN
        RAISE EXCEPTION 'Only lenses can be removed; hide the other items instead';
    END IF;

    IF p_target_type = 'lens' THEN
        IF v_action = 'remove' THEN
            DELETE FROM lens WHERE lens_id = p_target_id AND kind = 'topic';
        ELSE
            UPDATE lens SET status = CASE WHEN v_action = 'hide' THEN 'hidden' ELSE 'active' END
            WHERE lens_id = p_target_id AND kind = 'topic';
        END IF;
        v_done := FOUND;
    ELSIF p_target_type = 'chat_message' THEN
        UPDATE chat_message
        SET moderation_hidden_at = CASE WHEN v_action = 'hide' THEN CURRENT_TIMESTAMP END
        WHERE message_id = p_target_id;
        v_done := FOUND;
    ELSIF p_target_type = 'monoplace_answer' THEN
        UPDATE monoplace_answer
        SET moderation_hidden_at = CASE WHEN v_action = 'hide' THEN CURRENT_TIMESTAMP END
        WHERE answer_id = p_target_id;
        v_done := FOUND;
    ELSIF p_target_type = 'lovenote' THEN
        UPDATE lovenote
        SET status = CASE WHEN v_action = 'hide' THEN 'hidden' ELSE 'closed' END
        WHERE lovenote_id = p_target_id;
        v_done := FOUND;
    ELSE
        RAISE EXCEPTION 'Unknown item type';
    END IF;
    IF NOT v_done THEN
        RETURN FALSE;
    END IF;

    IF v_action IN ('hide', 'remove') THEN
        UPDATE item_report
        SET status = 'acted', reviewed_by = p_admin_user_id, reviewed_at = CURRENT_TIMESTAMP
        WHERE target_type = p_target_type AND target_id = p_target_id AND status = 'pending';
    END IF;
    INSERT INTO item_moderation_log(admin_user_id, target_type, target_id, action, reason)
    VALUES (p_admin_user_id, p_target_type, p_target_id, v_action, p_reason);
    RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION dismiss_item_reports(
    p_admin_user_id BIGINT, p_target_type TEXT, p_target_id BIGINT, p_notes TEXT DEFAULT NULL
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
    UPDATE item_report
    SET status = 'dismissed', reviewed_by = p_admin_user_id, reviewed_at = CURRENT_TIMESTAMP
    WHERE target_type = p_target_type AND target_id = p_target_id AND status = 'pending';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    IF v_count > 0 THEN
        INSERT INTO item_moderation_log(admin_user_id, target_type, target_id, action, reason)
        VALUES (p_admin_user_id, p_target_type, p_target_id, 'dismiss', p_notes);
    END IF;
    RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION get_item_moderation_log(
    p_admin_user_id BIGINT, p_limit INTEGER DEFAULT 50, p_offset INTEGER DEFAULT 0
)
RETURNS TABLE(
    log_id BIGINT, admin_user_id BIGINT, admin_username VARCHAR, target_type VARCHAR,
    target_id BIGINT, action VARCHAR, reason TEXT, created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
BEGIN
    IF NOT is_admin(p_admin_user_id) THEN
        RAISE EXCEPTION 'An active admin account is required';
    END IF;
    IF p_limit < 1 OR p_limit > 200 OR p_offset < 0 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    RETURN QUERY
    SELECT l.log_id, l.admin_user_id, a.username, l.target_type, l.target_id,
           l.action, l.reason, l.created_at
    FROM item_moderation_log l LEFT JOIN app_user a ON a.user_id = l.admin_user_id
    ORDER BY l.log_id DESC
    LIMIT p_limit OFFSET p_offset;
END;
$$;

-- ============================================================
-- 18. Rabbit holes
-- ============================================================
-- Where to go next from a post or a community. kind is one of: lens,
-- community, post, monoquestion, thetalk. ref_id is the id to open.
CREATE OR REPLACE FUNCTION get_rabbit_holes(
    p_viewer_id BIGINT DEFAULT NULL,
    p_post_id BIGINT DEFAULT NULL,
    p_community_id BIGINT DEFAULT NULL,
    p_limit INTEGER DEFAULT 5
)
RETURNS TABLE(kind TEXT, ref_id BIGINT, title TEXT, subtitle TEXT, reason TEXT)
LANGUAGE plpgsql
STABLE
AS $$
#variable_conflict use_column
DECLARE
    v_comm BIGINT := p_community_id;
    v_lens BIGINT[] := ARRAY[]::BIGINT[];
BEGIN
    IF p_limit < 1 OR p_limit > 20 THEN
        RAISE EXCEPTION 'Invalid pagination values';
    END IF;
    IF p_post_id IS NOT NULL THEN
        IF NOT can_view_post(p_post_id, p_viewer_id) THEN
            RETURN;
        END IF;
        SELECT p.community_id INTO v_comm FROM post p WHERE p.post_id = p_post_id;
        SELECT COALESCE(array_agg(pl.lens_id), ARRAY[]::BIGINT[]) INTO v_lens
        FROM post_lens pl JOIN lens l ON l.lens_id = pl.lens_id
        WHERE pl.post_id = p_post_id AND l.status = 'active' AND l.kind <> 'language';
    END IF;

    -- The post's own lenses.
    RETURN QUERY
    SELECT 'lens'::TEXT, l.lens_id, l.name::TEXT, (l.use_count || ' posts')::TEXT,
           'Lens on this post'::TEXT
    FROM lens l WHERE l.lens_id = ANY(v_lens)
    ORDER BY l.use_count DESC, l.name LIMIT p_limit;

    -- Communities behind those lenses, then the opposing communities.
    RETURN QUERY
    SELECT 'community'::TEXT, c.community_id, c.name::TEXT, c.category::TEXT,
           CASE WHEN c.community_id = v_comm THEN 'Where this was posted'
                WHEN EXISTS (SELECT 1 FROM community_relation r
                             WHERE r.community_id = v_comm AND r.related_id = c.community_id)
                     THEN 'Opposes the community this was posted in'
                ELSE 'Lens on this post points here' END
    FROM community c
    WHERE c.is_active
      AND (c.community_id = v_comm
           OR c.community_id IN (SELECT l.community_id FROM lens l
                                 WHERE l.lens_id = ANY(v_lens) AND l.kind = 'community')
           OR c.community_id IN (SELECT r.related_id FROM community_relation r
                                 WHERE r.community_id = v_comm))
    ORDER BY (c.community_id = v_comm) DESC, c.name
    LIMIT p_limit;

    -- Other posts that share a lens (newest, other communities first).
    IF p_post_id IS NOT NULL AND cardinality(v_lens) > 0 THEN
        RETURN QUERY
        SELECT 'post'::TEXT, q.post_id, left(q.content, 120)::TEXT,
               (c.name || ' by @' || u.username)::TEXT, 'Shares a lens with this post'::TEXT
        FROM (SELECT DISTINCT p.post_id, p.content, p.user_id, p.community_id, p.created_at
              FROM post_lens pl JOIN post p ON p.post_id = pl.post_id
              WHERE pl.lens_id = ANY(v_lens) AND p.post_id <> p_post_id
                AND p.deleted_at IS NULL AND p.status = 'published'
                AND can_view_post(p.post_id, p_viewer_id)) q
        JOIN app_user u ON u.user_id = q.user_id
        JOIN community c ON c.community_id = q.community_id
        ORDER BY (q.community_id IS DISTINCT FROM v_comm) DESC, q.created_at DESC
        LIMIT p_limit;
    END IF;

    -- The monthly question and the current TheTalk speaker.
    RETURN QUERY
    SELECT 'monoquestion'::TEXT, q.question_id, q.question_text::TEXT,
           to_char(q.month_start, 'YYYY-MM')::TEXT, 'This month''s question'::TEXT
    FROM mono_question q WHERE q.month_start <= current_month_start()
    ORDER BY q.month_start DESC LIMIT 1;

    IF v_comm IS NOT NULL THEN
        RETURN QUERY
        SELECT 'thetalk'::TEXT, w.user_id, ('@' || u.username)::TEXT,
               to_char(w.month_start, 'YYYY-MM')::TEXT, 'Spoke for this community on TheTalk'::TEXT
        FROM thetalk_winner w JOIN app_user u ON u.user_id = w.user_id
        WHERE w.community_id = v_comm
        ORDER BY w.month_start DESC LIMIT 1;
    END IF;
END;
$$;

-- ============================================================
-- 19. Maintenance
-- ============================================================
-- run_part3_maintenance() is safe to run every day:
--   * closes last month's TheTalk vote for communities that have no winner yet
--   * drops translations older than 180 days and usage rows older than 90 days
-- (Part 2's run_daily_maintenance() and publish_scheduled_posts() are
-- unchanged and still need their own schedule.)

CREATE OR REPLACE FUNCTION run_part3_maintenance()
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_winners INTEGER;
    v_trans INTEGER;
    v_usage INTEGER;
BEGIN
    v_winners := finalize_thetalk();
    DELETE FROM translation_cache WHERE created_at < CURRENT_TIMESTAMP - INTERVAL '180 days';
    GET DIAGNOSTICS v_trans = ROW_COUNT;
    DELETE FROM translation_usage WHERE day < CURRENT_DATE - 90;
    GET DIAGNOSTICS v_usage = ROW_COUNT;
    RETURN jsonb_build_object(
        'thetalk_winners_recorded', v_winners,
        'translations_pruned', v_trans,
        'usage_rows_pruned', v_usage,
        'ran_at', CURRENT_TIMESTAMP);
END;
$$;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
        BEGIN
            EXECUTE format('SELECT cron.schedule(%L, %L, %L)',
                'notenet-part3-daily', '25 3 * * *', 'SELECT run_part3_maintenance()');
            RAISE NOTICE 'pg_cron job notenet-part3-daily scheduled (daily at 03:25).';
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'pg_cron is installed but the Part 3 job could not be scheduled: %', SQLERRM;
        END;
    ELSE
        RAISE NOTICE 'pg_cron is not available. Call run_part3_maintenance() once a day from your backend.';
    END IF;
END;
$$;

-- The widening helper was only needed while this script ran.
DROP FUNCTION IF EXISTS notenet_widen_check(REGCLASS, TEXT, TEXT[]);

COMMIT;

-- ============================================================
-- END OF NOTENET PART 3
--
-- Quick reference (your backend supplies the AUTHENTICATED user's id):
--   Communities   get_communities, get_community, find_community,
--                 join_community, leave_community, get_my_communities,
--                 get_community_members, search_communities
--                 admin: create_community, update_community,
--                 set_community_active, set_community_opposite,
--                 add_search_alias, remove_search_alias, get_search_aliases
--   Lenses        get_lens_picker, search_lenses, create_lens,
--                 get_post_defaults, set_post_lenses, get_post_lenses,
--                 get_lens_posts   admin: create_language_lens
--   Posting       create_community_post, move_post_to_community,
--                 report_wrong_community, get_community_posts
--   Feeds         generate_mixed_feed, set_feed_communities,
--                 get_feed_communities  (the follow feed is still
--                 generate_user_feed from NoteNet.sql)
--   Name colors   get_name_color_status, apply_name_color, clear_name_color,
--                 get_active_name_color
--   Chat          get_community_rooms, can_send_chat, get_chat_messages,
--                 send_chat_message, delete_chat_message
--   MonoQuestion  get_mono_question, get_mono_question_history,
--                 submit_monoplace_answer, get_monoplace_answers,
--                 delete_monoplace_answer   admin: set_mono_question
--   TheTalk       cast_thetalk_vote, retract_thetalk_vote, get_my_thetalk_vote,
--                 get_thetalk_standings, get_thetalk_winners
--                 admin: admin_finalize_thetalk
--   LoveNote      can_send_lovenote, send_lovenote, get_lovenotes_received,
--                 get_lovenotes_sent, get_lovenote_messages,
--                 send_lovenote_message, close_lovenote,
--                 block_lovenote_sender, report via create_item_report
--                 admin: admin_get_lovenote_sender (logged)
--   Desk          get_user_settings, update_user_settings,
--                 set_relationship_status, get_desk_profile,
--                 add_close_friend, remove_close_friend, get_close_friends
--   Translation   get_translation_source, store_translation,
--                 translation_budget_left, record_translation_usage,
--                 get_post_language
--   Reports       create_item_report, get_item_reports, moderate_item,
--                 dismiss_item_reports, get_item_moderation_log
--   Rabbit holes  get_rabbit_holes
--   Scheduler     run_part3_maintenance (daily)
--   Settings      get_notenet_settings, set_notenet_setting (admin)
--
-- Membership is NOT needed to post, comment or read anything; it is needed
-- for community chat (plus the name color unless you switch that off), and
-- a week of membership is needed for the name color and for TheTalk votes.
-- ============================================================
