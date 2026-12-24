-- The role that requests run as. Every table with a policy shows it only the rows of the account in app.tenant_id;
-- the login of the server and of the jobs owns the tables and sees all.
DO $$ BEGIN
  CREATE ROLE vein_tenant NOLOGIN;
EXCEPTION WHEN duplicate_object OR unique_violation THEN NULL;
END $$;
GRANT vein_tenant TO CURRENT_USER;
GRANT USAGE ON SCHEMA public TO vein_tenant;
-- Your own tables too: give those with an owner a policy as the ones below have.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO vein_tenant;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE ON SEQUENCES TO vein_tenant;

CREATE FUNCTION app_tenant() RETURNS text LANGUAGE sql STABLE PARALLEL SAFE
  AS $$ SELECT NULLIF(current_setting('app.tenant_id', true), '') $$;

CREATE TABLE accounts (
  id         bigserial PRIMARY KEY,
  public_id  text NOT NULL UNIQUE,
  legal_name text NOT NULL CHECK (length(legal_name) BETWEEN 1 AND 200),
  status     text NOT NULL DEFAULT 'approved' CHECK (status IN ('approved', 'suspended')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz
);
ALTER TABLE accounts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_read ON accounts FOR SELECT TO vein_tenant USING ('account:' || public_id = app_tenant());

CREATE FUNCTION app_account_id() RETURNS bigint LANGUAGE sql STABLE PARALLEL SAFE
  AS $$ SELECT a.id FROM public.accounts a WHERE 'account:' || a.public_id = public.app_tenant() $$;
