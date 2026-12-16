# Legacy SQLCipher fixture

`legacy_v4.db` contains synthetic data encrypted by SQLCipher 4.5.2 community edition with its default SQLCipher 4 settings. The test key is `legacy-vault-test-key`.

Generate it with SQLCipher 4.5.2, starting without an existing output file:

```sh
sqlcipher legacy_v4.db < legacy_v4.sql
```

Tests copy the fixture before opening it, then verify that the current bundled SQLCipher can read and update it through the background database executor without changing its key or exposing plaintext.
