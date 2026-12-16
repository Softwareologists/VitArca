PRAGMA key = 'legacy-vault-test-key';
CREATE TABLE legacy_records (id TEXT PRIMARY KEY, value TEXT NOT NULL);
INSERT INTO legacy_records VALUES ('patient-1', 'Synthetic legacy patient');
