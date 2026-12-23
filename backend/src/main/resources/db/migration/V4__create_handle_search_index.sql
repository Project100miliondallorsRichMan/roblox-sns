CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE INDEX users_handle_trgm_idx ON users USING gin (handle gin_trgm_ops);
