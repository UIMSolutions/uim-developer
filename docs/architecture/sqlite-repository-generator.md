# SQLite repository generator 0.3.5b.3

Generate entity, repository and matching SQLite schema first. Run `uim generate persistence Stock --project sample-neko --database sqlite --field id:UUID --field name:string --field quantity:long --field active:bool`. Repeat key and unique constraints when applicable. Writes require canonical entity, port and schema plus runtime modules. SQL is quoted and parameterized, key conflicts return false, other constraints/errors throw. Explicit schema application required; existing file only, per-operation connections, no migration or registration. Supports codec subset; SysTime, ulong and Decimal are not supported. Generated adapters share runtime core/codecs. No cross-repository transaction, pagination or authorization. CI exercises CRUD, reopen, key-only custom key and parameter binding with real SQLite. Existing projects lacking runtime modules require manual upgrade.

Composite identities are supported since 0.3.7b, with ordered `--keys` or a canonical model catalog, full-key parameters and existing SQLite codec limits. See [Composite identities](composite-identities.md).

## Consolidation of uim-sqlite

[Legacy source, Apache-2.0](https://github.com/UIMSolutions/uim-sqlite/tree/02ee41fd8f730f539e25e3e339d5097a2ed087ce).
For newly generated concrete SQLite repositories the mapping is:

| Former helper | Generated adapter |
| --- | --- |
| has | `has(key)` binds the complete identity. An unassigned composite key returns false. |
| count | `count()` returns a signed 64-bit count for the whole table. |
| min, max, avg | `summarize_quantity(low, high, mean)` for a numeric field named quantity. One statement returns typed extrema and an approximate double average. Ignore outputs when false (empty table). |
| select, one | Existing `list()` in key order and `find(key, item)` for one row. |
| insert, update | Existing `create(item)` and `update(item)` bind values and constrain updates by key. |

These methods require a trusted repository scope. They do not filter tenants or
authorize callers. Keep tenant filtering in dedicated queries where needed.
Free-form SQL predicates, sort fragments, table wrappers, driver re-exports,
local library paths and build products are excluded. This is a migration of
functionality, not a compatible replacement for the legacy DUB package
`sqlite`. Existing projects and domain ports remain unchanged.
