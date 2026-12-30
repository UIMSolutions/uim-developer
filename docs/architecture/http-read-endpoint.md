# Read endpoint generator (0.3.6g / 0.3.7d)

The optional read endpoint generator combines the existing typed repository key, shared HTTP key codec, single-record read adapter and Problem Details runtime. The generated infrastructure is split into **one shared project-local** `httpreadendpoint.d` and small `readendpoint_<entity>.d` bindings. No new runtime dependency or JSON/identity implementation. Foundation 0.3.0 already provides resource-ID validation; the existing key codec uses it. Framework 26.12.4's text-only ID extraction is not suitable for this typed contract. Routing uses the app's existing vibe.d URLRouter.

## Generation

```sh
uim new service sample --json-requests
cd sample
uim generate entity Material --project sample --field number:long --field description:string --field internalNote:string
uim generate metadata Material --project sample --field number:long --field description:string --field internalNote:string --key number
uim generate repository --model metadata/entity_material.json --project sample
uim generate usecase --model metadata/entity_material.json --project sample
uim generate json --model metadata/entity_material.json --project sample
uim generate read --model metadata/entity_material.json --project sample --expose number --expose description
uim generate read-endpoint --model metadata/entity_material.json --project sample --expose number --expose description --dry-run
uim generate read-endpoint --model metadata/entity_material.json --project sample --expose number --expose description
```

Manual mode mirrors the read command: `uim generate read-endpoint Material --project sample --field number:long --field description:string --field internalNote:string --key number --expose number --expose description`.

Generated files:

- `source/project_sample/presentation/http/httpreadendpoint.d` — shared context, route validation and composition.
- `source/project_sample/presentation/http/readendpoint_material.d` — typed registration function and context aliases.

The generator reconstructs the canonical existing read adapter using the same model, key and **ordered** explicit projection. All read prerequisites and `httpkey.d` must match the canonical version. Scalar endpoints also accept the previous exact scalar-only key runtime; composite endpoints require the v1-capable runtime. It refuses missing or customized prerequisites, symlinks, existing destination files, and modified shared runtime. Subsequent entities reuse the exact same shared runtime. Preflight checks both output paths before creation; writes are exclusive, not a transactional two-file update (an interrupted write may require manual recovery). Dry run only previews the output.

Neither generation nor importing a module registers a route, modifies the manifest, rewrites an existing module or changes the application composition root. Custom code or projections must be reviewed manually.

## Explicit application composition

```d
import project_sample.presentation.http.readendpoint_material :
    MaterialReadContext, MaterialReadResolver, registerMaterialReadEndpoint;

// In the application's composition root, after implementing a real
// trusted resolver; no default authorization implementation is supplied.
registerMaterialReadEndpoint(router, "/api/materials/:id", resolveMaterialContext);
```

`MaterialReadResolver` is a `bool delegate(HTTPServerRequest, out MaterialReadContext)`.

- The application must authenticate the caller using trusted credentials, select the correct tenant/data scope, and construct a fresh use case and non-null object authorization policy for that request. Never treat an arbitrary client-supplied tenant or principal header as trusted identity.
- Return false when the request is denied; true requires both context members. The resolver must neither read the target record, modify route parameters, write responses, nor retain the request outside its lifetime.
- The registration function requires a non-null router and resolver, and a route of at most 512 bytes with static Foundation resource-ID segments and exactly one terminal `/:id`, such as `/api/v1/materials/:id`. No wildcard, other variable or percent escape is allowed. The caller must review route ordering/collisions and proxy normalization. Only GET is registered (URLRouter can fall back to GET for HEAD).
- After the resolver succeeds, the key codec validates the previously captured decoded router parameter. The read adapter performs object-level authorization before the lookup, verifies the returned key, and serializes only the selected fields. No default allow policy.
- Request context is local to each invocation. The runtime cannot verify that a caller's resolver really implements authentication and isolation; application composition and integration tests must enforce those properties.

| Result | HTTP |
|---|---|
| Resolver denies | 403, generic forbidden (authentication challenge, if required, is handled upstream) |
| Resolver exception, missing service/policy | 500, generic internal error |
| Authenticated context, invalid decoded key | 400, invalid fields; object policy and query not invoked |
| Valid key, policy denies | 403, generic forbidden |
| Authorized, missing record | 404 |
| Authorized, correct record | 200, allowlisted JSON projection |
| Policy/repository/encoding exception or mismatched key | 500, generic internal error |

The established response headers and error envelopes are retained. The module does not add authentication, automatic routing, collections, POST/PUT/PATCH/DELETE, pagination or query parsing. Mutations remain blocked by [Foundation #96](https://github.com/UIMSolutions/uim-foundation/issues/96).

CI compiles the binding for text, long and UUID keys. It tests generation preflight, exact projection match, exclusive writes, shared reuse and no route changes. Loopback HTTP tests exercise explicit registration with *synthetic test-only* principal headers and independent request contexts, authorization order, denial, invalid input, internal errors, no private fields and no registration of mutation or list routes. Earlier regressions remain active.

## Composite endpoints (0.3.7d)

Use the same model and ordered projection for `generate read` and `generate read-endpoint`; manual mode accepts `--keys plant,number,lot`. The same thin binding and shared runtime use the [composite key codec](http-key-codec.md). A route ending with `/:id` may accept one decoded `v1~...` segment, for example:

```text
/api/stock/v1~0001~0~12345678-1234-1234-1234-123456789abc
```

A trusted resolver must provide the scoped service and policy for the full Foundation typed key. Resolve before parsing; validate all components before object authorization; authorize before lookup; verify the entire returned key. No route activates automatically. Existing scalar bindings and shared endpoint core remain unchanged. Mutation generation remains blocked.

## OpenAPI design contract (0.3.8a)

After generating the canonical endpoint, use [the OpenAPI generator](openapi-generator.md) to document the same projection, typed path key and actual response contract. Route and security configuration remain explicit application responsibilities; documentation generation does not inspect deployed routes.
