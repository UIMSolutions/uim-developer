# Composite identities (Phase 0.3.7a)

An ERP record may identify a stock position by plant, numeric material number and lot UUID together. This increment supports **ordered, typed composite identities** in the existing Foundation EMF catalog, domain repository and instance-local memory adapter. It does not change scalar keys or require HTTP/SQL dependencies.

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
- The generator never edits the project's manifest. A write of a composite repository/memory adapter requires exact Foundation core 0.3.0 or existing Foundation JSON 0.3.0 (which depends on core); preview requires no dependency. In a project already opted in via JSON, omit the `printf` step.
- Manual generation uses the same `--keys plant,number,lot` for repository and memory persistence; use model mode to validate fields against canonical entity source before writing. Manual field existence/types/order are compile-time checked, not inferred by parsing D.
- SQL schema, SQLite/PostgreSQL adapters, single-record HTTP read and endpoint generation reject composite model catalogs, even in dry runs. Explicit composite options are not accepted by those scalar generators. The JSON entity codec itself is unchanged and treats fields as fields, not as a transport key format. No routing, authentication, authorization or mutation changes.
- Developer's own dependency upgrade is handled independently by PR #44. This increment reuses the already published Foundation APIs and does not add Framework to the generated domain.

CI runs the existing model-generated integration suite for LDC and DMD, including an actual Foundation 0.3.0 consumer, text/number/UUID distinction, CRUD by composite key, duplicate/malformed key rejection, matching canonical prerequisites, and rejection of unsupported backend/HTTP generation.
