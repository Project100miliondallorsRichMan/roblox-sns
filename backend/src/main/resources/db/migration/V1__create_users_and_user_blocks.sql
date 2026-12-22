CREATE TABLE users (
    roblox_user_id BIGINT PRIMARY KEY,
    roblox_username TEXT NOT NULL,
    handle VARCHAR(20) UNIQUE,
    handle_changed_at TIMESTAMPTZ,
    bio TEXT,
    status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'SUSPENDED')),
    last_text_submitted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE user_blocks (
    blocker_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    blocked_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (blocker_id, blocked_id),
    CONSTRAINT user_blocks_no_self_block CHECK (blocker_id <> blocked_id)
);

CREATE INDEX user_blocks_blocked_id_idx ON user_blocks (blocked_id);
