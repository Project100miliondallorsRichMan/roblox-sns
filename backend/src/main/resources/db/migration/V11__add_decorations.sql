ALTER TABLE users ADD COLUMN border TEXT CHECK (border IN ('SILVER', 'GOLD'));

ALTER TABLE posts DROP CONSTRAINT posts_bg_preset_check;
ALTER TABLE posts ADD CONSTRAINT posts_bg_preset_check
    CHECK (bg_preset IN ('CORAL', 'AMBER', 'MINT', 'SKY', 'LAVENDER', 'CHARCOAL', 'SUNSET', 'NIGHT'));
