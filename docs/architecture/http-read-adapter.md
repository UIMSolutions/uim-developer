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

The adapter preserves the typed key supported by the generated repository, including ordered composite identities since 0.3.7c (see below). It does not expose a list endpoint, parse an HTTP request body, or register routes. Mutation generation remains blocked pending the strict parser contract tracked in [Foundation #96](https://github.com/UIMSolutions/uim-foundation/issues/96). The original downstream boundary is recorded in [Developer #47](https://github.com/UIMSolutions/uim-developer/issues/47).

CI exercises dry runs, invalid projections, forbidden model overrides, modified runtime and dangling target rejection, no overwrite/no automatic registration, compilation for numeric and UUID keys, and real loopback HTTP success/error cases using a test-only scoped policy/repository seam. Both DMD and LDC run these tests without removing existing regressions.


For typed route parameters, use the optional [HTTP key codec](http-key-codec.md) before invoking the read adapter. Its conservative single-segment text grammar is explicit; custom business key formats require a reviewed transport adapter. Mapping a failed parse to `HttpProblemKind.invalidFields` preserves the existing 400 contract without modifying the read adapter.

For explicit registration with a trusted per-request context resolver, see the [Read endpoint generator](http-read-endpoint.md). It composes this adapter and the key codec without altering the existing generated file or its projection.

## Composite identities (0.3.7c)

Use `--model` with an ordered composite EMF catalog or `--keys plant,number,lot` in explicit manual mode. The same canonical entity, port, use case, JSON core, request and problem runtime prerequisites and public field allowlist apply. No new dependency beyond the already opted-in Foundation JSON 0.3.0 runtime.

- The policy receives the entire assigned Foundation `TypedIdentifier`, not a first-component fallback or joined string. The application must authenticate the caller, validate every component and scope the repository before calling.
- An unassigned composite identifier with both trusted context members present produces HTTP 400 `request.invalid_fields` without calling policy or repository. A missing policy or service remains generic HTTP 500, even for an unassigned key.
- An assigned key is authorized before lookup. The result is checked against the complete key using the generated domain `keyOf<Entity>(item)` function. A mismatch in any component produces the existing generic 500, with no record fields or diagnostic exposed. Only explicitly selected fields appear in successful responses; key fields are not implicitly public.
- Scalar generated output remains unchanged. `read-endpoint` rejects composite identities (including dry runs); the scalar URL key codec is not a composite transport contract. Route design, authentication, and input parsing remain explicit application responsibilities. Mutation generation remains blocked by Foundation #96.
- Integration tests exercise actual loopback responses, distinct synthetic caller scopes, unassigned keys, authorization ordering, mismatches in each text/numeric/UUID component, projection and error headers, and no route registration under DMD and LDC.
