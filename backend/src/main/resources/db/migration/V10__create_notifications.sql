CREATE TABLE notifications (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    recipient_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    actor_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    type TEXT NOT NULL CHECK (type IN ('LIKE', 'COMMENT', 'FOLLOW')),
    post_id BIGINT REFERENCES posts ON DELETE CASCADE,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT notifications_no_self_action CHECK (recipient_id <> actor_id),
    CONSTRAINT notifications_post_matches_type CHECK ((type = 'FOLLOW') = (post_id IS NULL))
);

CREATE INDEX notifications_recipient_id_idx ON notifications (recipient_id, id DESC);
CREATE INDEX notifications_actor_id_idx ON notifications (actor_id);
CREATE INDEX notifications_post_id_idx ON notifications (post_id);
CREATE UNIQUE INDEX notifications_once_idx ON notifications (recipient_id, actor_id, type, post_id)
    NULLS NOT DISTINCT WHERE type <> 'COMMENT';
