--liquibase formatted sql

--changeset car-tracker:auth-002-sms
-- SMS login: a verified phone number on the user, and the short-lived codes that prove it.
ALTER TABLE users ADD COLUMN IF NOT EXISTS phone VARCHAR(16);
ALTER TABLE users ADD COLUMN IF NOT EXISTS phone_verified_at TIMESTAMPTZ;

-- E.164 only. A number is stored only after it was verified, and belongs to one account.
ALTER TABLE users ADD CONSTRAINT users_phone_e164 CHECK (phone IS NULL OR phone ~ '^\+[1-9][0-9]{7,14}$');
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_phone ON users(phone) WHERE phone IS NOT NULL;

CREATE TABLE IF NOT EXISTS sms_codes (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    phone       VARCHAR(16) NOT NULL,
    purpose     VARCHAR(10) NOT NULL CHECK (purpose IN ('login', 'link')),
    -- Set for 'link' (the signed-in user who asked); NULL for 'login'.
    user_id     UUID REFERENCES users(id) ON DELETE CASCADE,
    -- Keyed hash of the code, never the code itself.
    code_hash   VARCHAR(64) NOT NULL,
    attempts    INTEGER NOT NULL DEFAULT 0,
    expires_at  TIMESTAMPTZ NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_sms_codes_phone ON sms_codes(phone, purpose, created_at DESC);
