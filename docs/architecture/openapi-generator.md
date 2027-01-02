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
