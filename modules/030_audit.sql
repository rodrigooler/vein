-- Append-only: no login changes or removes a row, except that a purge may cut a chain below its newest checkpoint once
-- the rows are 5 years old. The owner of the table can still truncate it: a file of audit-anchor kept elsewhere shows that.
CREATE TABLE audit_log (
  owner      text NOT NULL,
  seq        bigint NOT NULL CHECK (seq >= 1),
  actor      text NOT NULL,
  action     text NOT NULL,
  resource   text NOT NULL,
  ip_hash    text,
  request_id text,
  after_hash text,
  prev_hash  text,
  key_id     text NOT NULL,
  hash       text NOT NULL,
  created_at timestamptz NOT NULL,
  PRIMARY KEY (owner, seq),
  CHECK ((seq = 1) = (prev_hash IS NULL))
);
CREATE TABLE audit_checkpoints (
  owner      text NOT NULL,
  seq        bigint NOT NULL CHECK (seq >= 1),
  hash       text NOT NULL,
  key_id     text NOT NULL,
  created_at timestamptz NOT NULL,
  PRIMARY KEY (owner, seq)
);
CREATE FUNCTION audit_log_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' AND TG_TABLE_NAME = 'audit_log' AND OLD.created_at < now() - interval '5 years'
     AND OLD.seq < (SELECT max(c.seq) FROM public.audit_checkpoints c WHERE c.owner = OLD.owner) THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION '% is append-only', TG_TABLE_NAME;
END $$;
CREATE TRIGGER audit_log_no_change BEFORE UPDATE OR DELETE ON audit_log FOR EACH ROW EXECUTE FUNCTION audit_log_append_only();
CREATE TRIGGER audit_checkpoints_no_change BEFORE UPDATE OR DELETE ON audit_checkpoints FOR EACH ROW EXECUTE FUNCTION audit_log_append_only();
REVOKE ALL ON audit_log, audit_checkpoints FROM vein_tenant;
GRANT SELECT, INSERT ON audit_log TO vein_tenant;
GRANT SELECT ON audit_checkpoints TO vein_tenant;
ALTER TABLE audit_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_checkpoints ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_read ON audit_log FOR SELECT TO vein_tenant USING (owner = app_tenant());
CREATE POLICY tenant_append ON audit_log FOR INSERT TO vein_tenant WITH CHECK (owner = app_tenant());
CREATE POLICY tenant_read ON audit_checkpoints FOR SELECT TO vein_tenant USING (owner = app_tenant());
