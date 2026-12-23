CREATE TABLE posts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    author_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    post_type TEXT NOT NULL CHECK (post_type IN ('OUTFIT', 'TEXT_CARD')),
    outfit_data JSONB,
    bg_preset TEXT CHECK (bg_preset IN ('CORAL', 'AMBER', 'MINT', 'SKY', 'LAVENDER', 'CHARCOAL')),
    caption TEXT,
    topic_id BIGINT,
    like_count INTEGER NOT NULL DEFAULT 0 CHECK (like_count >= 0),
    comment_count INTEGER NOT NULL DEFAULT 0 CHECK (comment_count >= 0),
    is_hidden BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT posts_content_matches_type CHECK (
        (post_type = 'OUTFIT' AND outfit_data IS NOT NULL AND bg_preset IS NULL)
        OR (post_type = 'TEXT_CARD' AND outfit_data IS NULL AND bg_preset IS NOT NULL AND caption IS NOT NULL)
    )
);

CREATE INDEX posts_visible_id_idx ON posts (id DESC) WHERE NOT is_hidden;
CREATE INDEX posts_visible_author_id_idx ON posts (author_id, id DESC) WHERE NOT is_hidden;
CREATE INDEX posts_visible_topic_id_idx ON posts (topic_id, id DESC) WHERE NOT is_hidden;

CREATE TABLE follows (
    follower_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    following_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (follower_id, following_id),
    CONSTRAINT follows_no_self_follow CHECK (follower_id <> following_id)
);

CREATE INDEX follows_following_id_idx ON follows (following_id);
