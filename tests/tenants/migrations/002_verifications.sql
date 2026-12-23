CREATE TABLE verifications (id BIGSERIAL PRIMARY KEY, account_id BIGINT NOT NULL DEFAULT app_tenant() REFERENCES accounts(id), subject TEXT NOT NULL);
ALTER TABLE verifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant ON verifications USING (account_id = app_tenant()) WITH CHECK (account_id = app_tenant());
