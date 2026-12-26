import type { PoolClient } from "pg";

export interface Migration {
  id: string;
  up(client: PoolClient): Promise<void>;
}

/** Append new migrations; never edit or rename applied ones. */
export const migrations: Migration[] = [{
  id: "100_lit_world",
  async up(client) {
    await client.query(`
      CREATE TABLE users (
        id UUID PRIMARY KEY,
        email TEXT NOT NULL UNIQUE CHECK (email = lower(trim(email))),
        email_verified_at TIMESTAMPTZ,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        deleted_at TIMESTAMPTZ
      );
      CREATE TABLE players (
        id UUID PRIMARY KEY,
        user_id UUID REFERENCES users(id) ON DELETE CASCADE,
        display_name TEXT NOT NULL CHECK (length(trim(display_name)) > 0),
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE UNIQUE INDEX players_user_id_unique ON players (user_id) WHERE user_id IS NOT NULL;

      CREATE TABLE sessions (
        id UUID PRIMARY KEY,
        user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        token_hash TEXT NOT NULL UNIQUE,
        refresh_token_hash TEXT NOT NULL UNIQUE,
        previous_refresh_token_hash TEXT,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        expires_at TIMESTAMPTZ NOT NULL,
        absolute_expires_at TIMESTAMPTZ NOT NULL,
        revoked_at TIMESTAMPTZ,
        step_up_at TIMESTAMPTZ
      );
      CREATE INDEX sessions_user_id_index ON sessions (user_id) WHERE revoked_at IS NULL;
      CREATE INDEX sessions_previous_refresh_token_index ON sessions (previous_refresh_token_hash)
        WHERE previous_refresh_token_hash IS NOT NULL;

      CREATE TABLE passkeys (
        id UUID PRIMARY KEY,
        user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        credential_id TEXT NOT NULL UNIQUE,
        public_key BYTEA NOT NULL,
        counter BIGINT NOT NULL DEFAULT 0,
        transports JSONB,
        device_type TEXT,
        backed_up BOOLEAN,
        name TEXT NOT NULL DEFAULT 'Passkey',
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        last_used_at TIMESTAMPTZ
      );
      CREATE INDEX passkeys_user_id_index ON passkeys (user_id);

      CREATE TABLE auth_challenges (
        id UUID PRIMARY KEY,
        user_id UUID REFERENCES users(id) ON DELETE CASCADE,
        purpose TEXT NOT NULL CHECK (purpose IN ('passkey_registration', 'passkey_login')),
        challenge TEXT NOT NULL UNIQUE,
        expires_at TIMESTAMPTZ NOT NULL,
        used_at TIMESTAMPTZ,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );

      CREATE TABLE email_codes (
        id UUID PRIMARY KEY,
        email TEXT NOT NULL,
        purpose TEXT NOT NULL CHECK (purpose IN ('register', 'login', 'step_up')),
        code_hash TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5),
        expires_at TIMESTAMPTZ NOT NULL,
        used_at TIMESTAMPTZ,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE INDEX email_codes_active_index ON email_codes (email, purpose, expires_at) WHERE used_at IS NULL;

      CREATE TABLE auth_rate_limits (
        scope TEXT PRIMARY KEY,
        count INTEGER NOT NULL,
        window_started_at TIMESTAMPTZ NOT NULL
      );

      CREATE TABLE security_events (
        id UUID PRIMARY KEY,
        user_id UUID REFERENCES users(id) ON DELETE CASCADE,
        event_type TEXT NOT NULL,
        success BOOLEAN NOT NULL,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );

      CREATE TABLE deletion_intents (
        id UUID PRIMARY KEY,
        user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        confirmation_token_hash TEXT NOT NULL UNIQUE,
        expires_at TIMESTAMPTZ NOT NULL,
        completed_at TIMESTAMPTZ,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );

      CREATE TABLE strava_connections (
        player_id UUID PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
        athlete_id BIGINT NOT NULL,
        scope TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'reconnect_required')),
        access_token_ciphertext TEXT NOT NULL,
        refresh_token_ciphertext TEXT NOT NULL,
        access_token_expires_at TIMESTAMPTZ NOT NULL,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE TABLE strava_oauth_states (
        id UUID PRIMARY KEY,
        state_hash TEXT NOT NULL UNIQUE,
        player_id UUID NOT NULL REFERENCES players(id) ON DELETE CASCADE,
        session_id UUID NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        expires_at TIMESTAMPTZ NOT NULL,
        used_at TIMESTAMPTZ,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE INDEX strava_oauth_states_player_index ON strava_oauth_states (player_id);

      CREATE TABLE collectibles (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL CHECK (length(trim(name)) > 0),
        collectible_type TEXT NOT NULL CHECK (collectible_type IN ('landmark', 'mountain_pass')),
        primary_category TEXT CHECK (primary_category IN ('viewpoint', 'peak', 'castle', 'waterfall', 'place', 'mountain_pass')),
        latitude DOUBLE PRECISION NOT NULL CHECK (latitude BETWEEN -90 AND 90),
        longitude DOUBLE PRECISION NOT NULL CHECK (longitude BETWEEN -180 AND 180),
        radius_meters DOUBLE PRECISION NOT NULL CHECK (radius_meters > 0),
        elevation_m DOUBLE PRECISION CHECK (elevation_m BETWEEN -500 AND 9000),
        description TEXT,
        status TEXT NOT NULL DEFAULT 'published' CHECK (status IN ('published', 'archived')),
        tags TEXT[] NOT NULL DEFAULT '{}',
        source_type TEXT,
        source_external_id TEXT,
        source_url TEXT,
        source_attribution TEXT,
        wikidata_qid TEXT CHECK (wikidata_qid ~ '^Q[1-9][0-9]*$'),
        wikipedia_reference TEXT,
        enrichment_metadata JSONB,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE INDEX collectibles_position_index ON collectibles (latitude, longitude);
      CREATE UNIQUE INDEX collectibles_source_identity_unique ON collectibles (source_type, source_external_id)
        WHERE source_type IS NOT NULL;

      CREATE TABLE activities (
        id TEXT PRIMARY KEY,
        player_id UUID NOT NULL REFERENCES players(id) ON DELETE CASCADE,
        source_type TEXT NOT NULL CHECK (source_type IN ('fit', 'strava')),
        source_external_id TEXT,
        activity_type TEXT NOT NULL CHECK (activity_type IN ('cycling', 'running', 'hiking', 'walking', 'unknown')),
        started_at TIMESTAMPTZ NOT NULL,
        distance_meters DOUBLE PRECISION CHECK (distance_meters >= 0),
        duration_seconds DOUBLE PRECISION CHECK (duration_seconds >= 0),
        elevation_gain_m DOUBLE PRECISION CHECK (elevation_gain_m >= 0),
        collected_count INTEGER NOT NULL CHECK (collected_count >= 0),
        light_style TEXT NOT NULL DEFAULT 'sodium' CHECK (light_style IN ('sodium', 'neon', 'aurora', 'ember')),
        light_style_chosen_at TIMESTAMPTZ,
        lit_lines TEXT[] NOT NULL,
        highlights JSONB,
        replay_snapshot JSONB NOT NULL,
        fingerprint_version INTEGER,
        fingerprint_started_at TIMESTAMPTZ,
        fingerprint JSONB,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE INDEX activities_player_started_at_index ON activities (player_id, started_at DESC, id DESC);
      CREATE INDEX activities_player_fingerprint_start_index ON activities (player_id, fingerprint_started_at)
        WHERE fingerprint IS NOT NULL;
      CREATE UNIQUE INDEX activities_player_source_external_id_unique
        ON activities (player_id, source_type, source_external_id) WHERE source_external_id IS NOT NULL;

      CREATE TABLE activity_events (
        id UUID PRIMARY KEY,
        activity_id TEXT NOT NULL REFERENCES activities(id) ON DELETE CASCADE,
        source_id TEXT NOT NULL,
        event_type TEXT NOT NULL CHECK (event_type = 'collectible_collected'),
        activity_timestamp DOUBLE PRECISION NOT NULL,
        latitude DOUBLE PRECISION NOT NULL,
        longitude DOUBLE PRECISION NOT NULL,
        collectible_name TEXT NOT NULL,
        collectible_type TEXT NOT NULL,
        collectible_category TEXT,
        repeat BOOLEAN NOT NULL DEFAULT false,
        UNIQUE (activity_id, source_id)
      );
    `);
  }
}, {
  id: "101_new_activities",
  async up(client) {
    // What was there before the update was seen already and must not show up as new.
    await client.query(`
      ALTER TABLE activities ADD COLUMN noticed_at TIMESTAMPTZ, ADD COLUMN opened_at TIMESTAMPTZ;
      UPDATE activities SET noticed_at = created_at, opened_at = created_at;
    `);
  }
}, {
  id: "102_incoming_activities_and_push",
  async up(client) {
    await client.query(`
      ALTER TABLE activities DROP CONSTRAINT activities_source_type_check;
      ALTER TABLE activities ADD CONSTRAINT activities_source_type_check CHECK (source_type IN ('fit', 'strava', 'garmin'));
      CREATE TABLE push_devices (
        token TEXT PRIMARY KEY,
        player_id UUID NOT NULL REFERENCES players(id) ON DELETE CASCADE,
        session_id UUID NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        bundle_id TEXT NOT NULL,
        locale TEXT NOT NULL CHECK (locale IN ('de', 'en')),
        environment TEXT CHECK (environment IN ('sandbox', 'production')),
        updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
      );
      CREATE INDEX push_devices_player_index ON push_devices (player_id);
      CREATE TABLE incoming_activities (
        player_id UUID NOT NULL REFERENCES players(id) ON DELETE CASCADE,
        source_type TEXT NOT NULL CHECK (source_type IN ('garmin')),
        external_id TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('waiting', 'imported', 'skipped', 'failed')),
        details JSONB NOT NULL DEFAULT '{}',
        attempts INTEGER NOT NULL DEFAULT 0,
        next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        activity_id TEXT REFERENCES activities(id) ON DELETE SET NULL,
        announced_at TIMESTAMPTZ,
        created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        PRIMARY KEY (player_id, source_type, external_id)
      );
    `);
  }
}, {
  // Activities imported from Strava stay, with their source: it still tells them from an upload of the same ride.
  id: "103_remove_strava",
  async up(client) {
    await client.query("DROP TABLE strava_oauth_states, strava_connections");
  }
}];
