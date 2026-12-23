CREATE TABLE comments (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    post_id BIGINT NOT NULL REFERENCES posts ON DELETE CASCADE,
    author_id BIGINT NOT NULL REFERENCES users ON DELETE CASCADE,
    content TEXT NOT NULL,
    is_hidden BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX comments_visible_post_id_idx ON comments (post_id, id DESC) WHERE NOT is_hidden;
CREATE INDEX comments_author_id_idx ON comments (author_id);
