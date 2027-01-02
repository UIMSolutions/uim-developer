# OpenAPI read contract generator (0.3.8a)

Generate an independent OpenAPI **3.1.0** JSON document per existing generated read endpoint. This is a design/consumer contract, not route discovery, registration, authentication or deployment verification.

```sh
uim generate openapi --model metadata/entity_stockposition.json --project inventory \
  --expose plant --expose quantity --route /api/stock/:id --dry-run
uim generate openapi --model metadata/entity_stockposition.json --project inventory \
  --expose plant --expose quantity --route /api/stock/:id
```

The preview writes only valid JSON to stdout and no files, even outside a generated project. The write command creates `docs/openapi_stockposition.json` exclusively in the existing non-symlink docs directory; the complete canonical read endpoint, runtime, read adapter, key runtime and all their prerequisites must exist with the exact same model, ordered identity and ordered projection. Manual mode accepts the same field/key options as `read-endpoint` plus a required `--route`. The route must match the runtime grammar (static segments and one terminal `/:id`); the document converts that terminal placeholder to `{id}`. Review and explicitly register that exact route in the application composition root. The command cannot prove that the route was actually registered.

## Contract

- One GET operation, one required path parameter, 200 JSON projection and fixed 400/403/404/500 Problem Details responses, with `Cache-Control: no-store` and `X-Content-Type-Options: nosniff`. Unexposed field names are not included; required properties match the public projection and additional properties are disallowed.
- All decoded path keys are strings; scalar and v1 composite grammar, length bounds and exact range descriptions correspond to [the HTTP key codec](http-key-codec.md). Schema patterns describe syntax and length; numeric token ranges remain authoritative in the runtime and are not fully expressed by regex. Raw proxy URL normalization is outside this contract.
- Foundation schema generation supplies the primitive schema vocabulary. The generated JSON codec uses decimal strings for 64-bit integers, canonical lowercase UUID strings, D Date ISO-extended text, and finite numbers for float/double. SysTime remains rejected for exposed fields. Schema patterns and range descriptions are not a replacement for the codec.
- No security scheme is guessed: the operation explicitly describes the trusted resolver requirement and marks it with `x-uim-requires-trusted-resolver: true`. The API author must document the real authentication and security scheme and review the contract before publication; omission is not a claim that unauthenticated access is allowed. No servers, list routes, POST/PUT/PATCH/DELETE, request bodies, or upstream authentication challenges are generated.
- Existing runtime files remain byte-compatible. No source, manifests, routes or security settings are changed by contract generation. An existing document is never overwritten; review the preview and explicitly replace a stale document in the project as needed.

DMD/LDC CI checks model/manual preview equivalence, canonical prerequisites, exclusive/symlink-safe writes, invalid route and projection rejection, scalar and composite wire schemas, status, media type, exact fields, error constants and headers against loopback requests to the actual generated endpoints. These are targeted contract checks, not a complete external OpenAPI specification validator.

## Project OpenAPI bundle (0.3.8b)

A project can produce a single independent OpenAPI 3.1 document with 1–64 explicitly chosen generated GET endpoints:

```sh
uim generate openapi-bundle --project inventory \
  --endpoint metadata/entity_material.json --route /api/materials/:id --expose code --expose description \
  --endpoint metadata/entity_stockposition.json --route /api/stock/:id --expose plant --expose quantity \
  --dry-run
```

Each `--endpoint` starts a group containing one canonical single-entity Foundation EMF model file, one explicit route and an ordered public field allowlist. The project is shared by all groups; no manual field or identity override is allowed. Group order does not change the document. Duplicate/case-conflicting entity names (including generated filenames and operation IDs) or route paths are rejected rather than silently merged. The input importer retains its 1 MiB per-catalog cap, and each group accepts at most 256 public fields.

Omit `--dry-run` to exclusively create `docs/openapi.json` in the existing non-symlink docs directory. All groups must pass the same canonical project, read adapter, key/runtime and endpoint preflight as the individual generator before any file is created. The bundle neither reads nor requires individual OpenAPI documents. It does not import arbitrary OpenAPI JSON, discover routes, resolve external references, modify the route composition or overwrite existing documents.

`components.schemas` contains a separate `Read<Entity>` success projection for each entity and the four fixed status-specific problem schemas. `components.responses` contains the corresponding reusable problem responses with the established media type and headers. GET operations use only local, generated component references. A resolved bundled operation is structurally identical to its single-entity contract, including its typed path key, explicit projection and trusted-resolver requirement.

The result is machine-readable for applications such as uim-studio (raw JSON preview). It is a design document: the caller must explicitly register and verify routes, supply the real application security scheme before publication, and review for infrastructure/proxy route collisions beyond the generated set. No collection or mutation endpoints are advertised or enabled. CI resolves the local references and compares the contracts to the individual documents, then checks real scalar and composite HTTP responses against both. This is targeted contract verification, not full external OpenAPI validation.

## Offline verification and compatibility (0.3.8c)

    uim openapi verify docs/openapi_stockposition.json
    uim openapi verify docs/openapi.json
    uim openapi compare baseline.json docs/openapi.json

The commands are read-only and use Foundation's bounded JSON codec plus the
existing OpenAPI generator's wire schema, path grammar and problem contract.
They accept only the canonical generated 3.1 read profile (one inline GET or
1–64 bundled GETs), with optional surrounding whitespace. Files must be
regular, non-symlink files; reads are capped at 8 MiB per file and JSON nesting
at 32 containers. Duplicate keys, reformatting, unsupported schema features,
extra methods/security settings, unknown/unused components, and foreign,
dangling or cyclic references are rejected. References are never fetched:
the expected local names and components are reconstructed. Canonical encoding
is intentionally required until a shared strict parser is available.

The JSON report has profile "uim-read-openapi-0.1", valid, and issues.
Verification also reports operations. Comparison reports compatible (null
if either input is invalid) and a deterministic changes array. Issue codes
are input_limit, input_unreadable, invalid_json, noncanonical_json and
unsupported_profile. Each issue identifies document, baseline or candidate;
raw input and local paths are not echoed. Change codes are route_added,
route_removed, operation_id_changed, path_key_changed, projection_changed
and project_changed, with path (empty for project-wide change) and
incompatible.

Exit codes: 0 = valid / compatible; 1 = valid but incompatible comparison;
2 = invalid input or bad usage. Bad usage prints usage to stderr instead of a
report. Adding a new route alone is compatible. Removing/renaming an existing
route, changing the project or operation ID, key type/order/bounds, or any
public response projection is incompatible (even adding a required field to
a closed response). Reordering required properties and changing from inline
to generated shared components is compatible when the operation is otherwise
equivalent. A change to fixed problem status, security marker or headers
fails profile verification instead of being silently allowed.

This checks the document only. It cannot infer private key field names from
their wire schema, verify actual deployed routes, authentication, authorized
tenant scope, or guarantee that a producer uses the approved domain model.
It is not a full OpenAPI 3.1 validator and deliberately rejects manually
edited/extended contracts. Treat local files as inputs under the caller's
control; the regular-file check is not a sandbox for hostile concurrent
filesystem changes.
