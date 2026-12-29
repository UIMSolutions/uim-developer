# PostgreSQL repository generator (0.3.5c.3)

Generate from explicit fields or a model catalog, with matching canonical entity, port and PostgreSQL DDL. Requires postgrescore and postgrescodec from a new PostgreSQL scaffold. Uses libpq parameter binding and existing codecs, per-operation connections, dedicated database and trusted search_path. Duplicate primary key returns false; other constraints throw. No automatic schema application, transaction coordination or pagination. SysTime and Decimal deferred. CI provisions a disposable database and exercises model-based CRUD with ulong.max, UUID and quoted text. SQLite and memory behavior unchanged.

Composite identities are supported since 0.3.7b, with ordered `--keys` or a canonical model catalog, numbered full-key parameters and the existing libpq codecs. See [Composite identities](composite-identities.md).
