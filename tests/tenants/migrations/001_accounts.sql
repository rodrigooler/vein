-- The app's own schema; it's applied before the tables of model.blood.
BEGIN;
SET lock_timeout = '3s';
CREATE TABLE accounts (id BIGSERIAL PRIMARY KEY, name TEXT NOT NULL DEFAULT 'São "Zé"; $1 \ ok');
/* scopes: "read" or "read write" /* nested; */ */
CREATE TABLE api_keys (key_hash TEXT PRIMARY KEY, account_id BIGINT NOT NULL REFERENCES accounts(id), scopes TEXT NOT NULL);
CREATE TABLE sessions (token_hash TEXT PRIMARY KEY, account_id BIGINT NOT NULL REFERENCES accounts(id), csrf TEXT NOT NULL);
-- A name that cyanblood uses too.
CREATE TABLE idempotency_keys (id BIGSERIAL PRIMARY KEY);
CREATE FUNCTION app_tenant() RETURNS BIGINT LANGUAGE plpgsql STABLE AS $body$
BEGIN
    RETURN nullif(current_setting('app.tenant_id', true), '')::bigint; -- no tenant; no row
END;
$body$;
-- pg_monitor stands for the app's role: it exists everywhere, owns nothing and obeys row level security.
ALTER DEFAULT PRIVILEGES GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO pg_monitor;
ALTER DEFAULT PRIVILEGES GRANT USAGE ON SEQUENCES TO pg_monitor;
COMMIT;
