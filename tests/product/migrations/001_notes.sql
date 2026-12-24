CREATE TABLE notes (
  id    text PRIMARY KEY,
  owner text NOT NULL,
  words text NOT NULL
);
ALTER TABLE notes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON notes TO vein_tenant USING (owner = app_tenant()) WITH CHECK (owner = app_tenant());
