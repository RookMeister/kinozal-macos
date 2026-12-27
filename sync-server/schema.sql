-- The history of one person's devices. Nothing here opens the site: no password, no video.
CREATE TABLE IF NOT EXISTS meta (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    epoch TEXT NOT NULL,             -- a new database: the devices send everything again
    revision INTEGER NOT NULL        -- the last number given to a record
);
INSERT OR IGNORE INTO meta (id, epoch, revision) VALUES (1, lower(hex(randomblob(8))), 0);

CREATE TABLE IF NOT EXISTS devices (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    token_hash TEXT NOT NULL UNIQUE, -- SHA-256; the token itself is only on the device
    created_at INTEGER NOT NULL,
    seen_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS codes (
    code_hash TEXT PRIMARY KEY,
    expires_at INTEGER NOT NULL,
    tries INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS records (
    account TEXT NOT NULL,           -- the site account's number: histories don't mix
    kind TEXT NOT NULL,
    id TEXT NOT NULL,
    stamp INTEGER NOT NULL,          -- when it was changed on a device, ms since 1970: the later one stands
    data TEXT,                       -- JSON; NULL: taken back
    device TEXT NOT NULL,
    revision INTEGER NOT NULL,
    PRIMARY KEY (account, kind, id)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS records_revision ON records (account, revision);
