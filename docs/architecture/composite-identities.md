# Composite identities (Phases 0.3.7a–d)

An ERP record may identify a stock position by plant, numeric material number and lot UUID together. This increment supports **ordered, typed composite identities** in the existing Foundation EMF catalog, domain repository, instance-local memory adapter, SQLite/PostgreSQL adapters, and opt-in typed HTTP read adapter. Scalar keys are unchanged; the domain and persistence generators do not require HTTP dependencies.

## Use

```sh
uim new neko-app inventory --database memory
cd inventory
uim generate entity StockPosition --project inventory --field plant:string --field number:long --field lot:UUID --field quantity:long
uim generate metadata StockPosition --project inventory --field plant:string --field number:long --field lot:UUID --field quantity:long --keys plant,number,lot
# Explicitly opt in (existing --json-requests projects already have Foundation JSON 0.3.0).
printf '\\ndependency "uim-foundation:core" version="0.3.0"\\n' >> dub.sdl
uim generate repository --model metadata/entity_stockposition.json --project inventory
uim generate usecase --model metadata/entity_stockposition.json --project inventory
uim generate persistence --model metadata/entity_stockposition.json --project inventory --database memory
dub test
```

- `--keys` accepts 2–8 comma-separated distinct names in entity declaration order; `--key` retains scalar behavior. Mixing or repeating these options is rejected. Composite types are restricted to the existing string, int, uint, long, ulong and UUID vocabulary.
- Canonical EMF schema 0.1 already supports `identityFields` arrays. Import/export keeps every identity component and rejects noncanonical, unsupported or reordered metadata. No new interchange format.
- Generated `StockPositionIdentity` derives each component type via `typeof` from the D entity, opts into Foundation's `isCompositeKey` and uses `TypedIdentifier!("project_inventory.StockPosition", StockPositionIdentity)` as the repository key. `keyOfStockPosition(item)` derives the entire key. The generated static assertions verify permissible types and field order. There is no delimiter concatenation, numeric coercion, or surrogate.
- Key extraction preserves text (including leading zeros), zero and UUID values without adding component-level business rules. Domain validation remains the application's responsibility. Unassigned identifiers do not identify a stored record. The memory adapter uses Foundation's key value semantics and instance-local storage. The existing use case uses the same typed port.
- The generator never edits the project's manifest. A write of a composite repository or persistence adapter requires exact Foundation core 0.3.0 or existing Foundation JSON 0.3.0 (which depends on core); preview requires no dependency. In a project already opted in via JSON, omit the `printf` step.
- Manual generation uses the same `--keys plant,number,lot` for repository, schema and persistence; use model mode to validate fields against canonical entity source before writing. Manual field existence/types/order are compile-time checked, not inferred by parsing D.
- Single-record HTTP read adapters now support ordered composite identities (0.3.7c). Since 0.3.7d the endpoint generator supports composite catalogs and ordered options with the explicit v1 transport codec; registration remains an application responsibility. The JSON entity codec itself is unchanged and treats fields as fields, not as a transport key format. No automatic routing, authentication or mutation changes. The typed read adapter requires an explicit authorization policy.
- Developer's own dependency upgrade is handled independently by PR #44. This increment reuses the already published Foundation APIs and does not add Framework to the generated domain.

CI runs the existing model-generated integration suite for LDC and DMD, including an actual Foundation 0.3.0 consumer, text/number/UUID distinction, CRUD by composite key, duplicate/malformed key rejection, matching canonical prerequisites, and rejection of unsupported SQL field types and invalid composite transport keys.

## SQL persistence (0.3.7b)

Select `--database sqlite` or `--database postgres` when creating a database-enabled project. After generating the entity, metadata, port and use case as above, replace the memory adapter command with the desired SQL commands:

```sh
uim generate schema --model metadata/entity_stockposition.json --project inventory --database sqlite
uim generate persistence --model metadata/entity_stockposition.json --project inventory --database sqlite
```

For PostgreSQL, use `postgres` in both commands. Apply the reviewed schema explicitly using the application's deployment process. The generator does not alter existing manifests, schemas, database rows, migration registries or production routes.

- DDL emits one ordered table-level `PRIMARY KEY ("plant", "number", "lot")`, with each component `NOT NULL`. Individual components are not implicitly unique. The existing `--unique` option applies only to non-key fields and must be identical for schema and persistence.
- Inserts target the **complete** primary key in `ON CONFLICT`. A duplicate composite identity returns false. Other constraint violations remain errors.
- Lookups, updates and deletes match all components with separate parameter bindings (SQLite `?`, PostgreSQL `$1`, etc.). Updates never assign the key components; for a key-only entity the adapter performs an existence-preserving self-assignment of the first column. An unassigned Foundation identifier returns false before a lookup/delete.
- The existing shared codecs retain their restrictions: SQLite rejects `ulong` and adapters reject unsupported `SysTime` fields; PostgreSQL supports `ulong` via its existing numeric codec. The application's validation, scope/authorization and transaction boundaries remain its responsibility.
- The adapter requires the same canonical repository, entity and schema, including the complete key and unique fields. Existing or symlinked outputs are not overwritten. Use `--dry-run` to preview without writes. Manual `--keys` supports the same ordered field list.
- CI exercises the same generated repository tests on both real database engines with LDC and DMD, including distinct text/numeric/UUID components, numeric boundaries, bound quoted text, duplicate primary and unique constraints, missing/unassigned keys, reopening, key-only updates and tampered prerequisites.

## HTTP read adapter (0.3.7c)

For an opted-in HTTP project with a canonical generated entity, repository, use case, JSON core and problem/request runtime, generate `read` using the composite catalog and explicit `--expose` fields. The generated writer rejects unassigned keys before policy/lookup and compares the entire returned key against the authorized key. The read adapter itself neither registers routes nor parses URLs. See [Composite HTTP key codec](http-key-codec.md) and [Read endpoint generator](http-read-endpoint.md) for the opt-in v1 transport and explicit registration. See [Read adapter contract](http-read-adapter.md).
