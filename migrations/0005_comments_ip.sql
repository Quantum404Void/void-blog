-- Migration 0005: Add ip column for comment rate limiting
ALTER TABLE comments ADD COLUMN ip TEXT NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS idx_comments_slug_ip ON comments(slug, ip, created_at DESC);
