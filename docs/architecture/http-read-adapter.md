# Single-record HTTP read adapter (0.3.6e)

The opt-in `uim generate read` command composes the existing generated repository key, use case's `find`, shared `jsoncore.encodeField`, Foundation 0.3.0's `serializeDocument`, and the HTTP problem adapter. It adds only a presentation module; no new runtime dependency, router, database change or framework API duplication. The framework's generic error writer is not used for the established allowlisted Problem Details contract.

## Generation

```sh
uim new service sample --json-requests
cd sample
uim generate entity Material --project sample --field number:long --field description:string --field internalNote:string
uim generate metadata Material --project sample --field number:long --field description:string --field internalNote:string --key number
uim generate repository --model metadata/entity_material.json --project sample
uim generate usecase --model metadata/entity_material.json --project sample
uim generate json --model metadata/entity_material.json --project sample
uim generate read --model metadata/entity_material.json --project sample --expose number --expose description --dry-run
uim generate read --model metadata/entity_material.json --project sample --expose number --expose description
```

The command writes `source/project_sample/presentation/http/read_material.d`. The explicit alternative is `uim generate read Material --project sample --field number:long --field description:string --field internalNote:string --key number --expose number --expose description`. Model mode does not permit overriding imported fields or identity. At least one exposed field is required; unknown or repeated fields and unsupported keys or exposed types are rejected. Only the selected fields are serialized, including 64-bit integers as decimal strings via the shared field codec. The adapter does not invoke the full-entity encoder. Selecting no field is not an implicit full-entity view.

For writes, canonical entity, port, use case, shared JSON core, request and problem modules must already exist and match the current generator. Existing customized files must be reviewed manually. Preflight uses non-symlink path checks, and writes use exclusive creation. Dry run is a standalone preview, not confirmation of current project prerequisites. No manifest, other generated file or route is edited.

## Integration boundary

The generated function has the signature (for the example above):

```d
alias MaterialReadPolicy = bool delegate(MaterialKey);
void writeMaterialRead(HTTPServerResponse res, MaterialUseCases service,
    MaterialKey key, MaterialReadPolicy authorize);
```

Authenticate the caller and parse/validate the route key before calling this function. Pass a policy bound to that caller and a repository already restricted to the correct tenant and data scope. The policy must make an object/key-level authorization decision before lookup, without relying on existence disclosure. No default allow policy or example production endpoint is provided. If a business policy cannot decide using the key and caller context, implement a different authorized query in the application instead of bypassing this contract. The adapter is not a security boundary by itself or a complete authentication/authorization implementation.

| Condition | Response |
|---|---|
| Authorized, matching record | 200 application/json (explicit public fields) |
| Policy denies | 403 application/problem+json |
| Authorized but missing | 404 application/problem+json |
| Null policy/use case, mismatched returned key, policy/repository/encoding exception, or serialized body over 1 MiB | 500 application/problem+json |

Responses use `Cache-Control: no-store` and `X-Content-Type-Options: nosniff`. The output is serialized before response headers are committed. The 1 MiB response cap checks the serialized result, not peak memory; domain and repository rules still need to bound individual field sizes. Transport write failures propagate and a committed response must not be retried. Exceptions are not reflected in the body; production observability must be designed separately.

The adapter preserves the typed single key currently supported by the generated repository (string, UUID, signed or unsigned integer); composite identities require a future explicit repository contract. It does not expose a list endpoint, parse an HTTP request body, or register routes. Mutation generation remains blocked pending the strict parser contract tracked in [Foundation #96](https://github.com/UIMSolutions/uim-foundation/issues/96) and [Developer #47](https://github.com/UIMSolutions/uim-developer/issues/47).

CI exercises dry runs, invalid projections, forbidden model overrides, modified runtime and dangling target rejection, no overwrite/no automatic registration, compilation for numeric and UUID keys, and real loopback HTTP success/error cases using a test-only scoped policy/repository seam. Both DMD and LDC run these tests without removing existing regressions.


For typed route parameters, use the optional [HTTP key codec](http-key-codec.md) before invoking the read adapter. Its conservative single-segment text grammar is explicit; custom business key formats require a reviewed transport adapter. Mapping a failed parse to `HttpProblemKind.invalidFields` preserves the existing 400 contract without modifying the read adapter.

For explicit registration with a trusted per-request context resolver, see the [Read endpoint generator](http-read-endpoint.md). It composes this adapter and the key codec without altering the existing generated file or its projection.
