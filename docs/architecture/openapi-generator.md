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
