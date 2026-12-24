-- One data key per account, sealed by a master key that never reaches the database.
CREATE TABLE tenant_data_keys (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner       text NOT NULL,
  key_id      text NOT NULL,
  wrapped_key text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  retired_at  timestamptz,
  UNIQUE (owner, key_id)
);
CREATE UNIQUE INDEX tenant_data_keys_active_owner_idx ON tenant_data_keys (owner) WHERE retired_at IS NULL;
REVOKE ALL ON tenant_data_keys FROM vein_tenant;
GRANT SELECT, INSERT ON tenant_data_keys TO vein_tenant;
ALTER TABLE tenant_data_keys ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON tenant_data_keys TO vein_tenant USING (owner = app_tenant() OR owner = 'shared') WITH CHECK (owner = app_tenant() OR owner = 'shared');
