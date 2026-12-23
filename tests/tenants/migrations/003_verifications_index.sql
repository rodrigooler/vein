-- Cannot run inside a transaction.
CREATE INDEX CONCURRENTLY verifications_account_idx ON verifications (account_id, id);
