# HTTP key codec (0.3.6f / 0.3.7d)

The optional shared `presentation/http/httpkey.d` module converts **already decoded** single route parameters into the generated repository key alias. It uses Foundation 0.3.0's `isValidId`, `maxIdLength` and `tryParseUUID`, and Phobos' checked integer conversion with canonical round-trip validation. Foundation's JSON subpackage already depends on Foundation core at the same release; no extra dependency is added. Framework 26.12.4's `extractId` returns the last URI segment without typed validation and strips a trailing slash/query; the codec deliberately does not extract or decode URIs.

## Generate

```sh
uim new service sample --json-requests
# Or in an earlier opted-in generated project:
uim generate key --project sample --dry-run
uim generate key --project sample
```

The existing-project command requires exactly the established Foundation JSON 0.3.0 manifest dependency. It only creates the new module using the exclusive non-symlink writer; it never alters other files. The dry run is a preview, not confirmation of current prerequisites. New webapp and neko-app projects with `--json-requests` also include it. Default templates remain unchanged.

## Contract

For scalar keys, `tryParseHttpKey(T)(string segment, ref T result)` accepts 1–64 bytes, returns false for invalid input and leaves the previous result unchanged. Unsupported types fail to compile.

| Repository key | Accepted format | Rejected examples |
|---|---|---|
| `string` | Foundation resource ID: ASCII alphanumeric first character, followed by ASCII alphanumerics, dot, underscore or hyphen; case and leading zeros preserved | empty, leading punctuation, whitespace, slash, backslash, percent, Unicode |
| `int`, `long` | Canonical signed decimal within type range | plus sign, leading zeros except zero, negative zero, overflow, exponent |
| `uint`, `ulong` | Canonical unsigned decimal within type range | negative, plus sign, alternate spellings, overflow |
| `UUID` | Lowercase canonical 36-character hyphenated UUID | uppercase, compact, whitespace, malformed |

Examples: string `000123` stays `000123`; as a numeric key it is rejected. Signed minima and unsigned maxima are preserved without conversion to floating point. Nil UUID and numeric zero are syntactically valid; domain authorization and assignment rules remain separate. The conservative text grammar is intentionally not an arbitrary ERP text identifier grammar. Unicode, spaces and arbitrary business text remain unsupported; composite keys use the explicit versioned contract below.

## Composition with single-record reads

Use URLRouter's already decoded `req.params` value, not a raw URI or a query parameter. The vibe-http router decodes placeholders; the codec never decodes again. Encoded unreserved characters can already have been normalized by the router. This is a decoded-key contract, not a canonical raw-URI or proxy-routing security guarantee. Configure and test proxy/router normalization separately.

```d
import project_sample.presentation.http.httpkey : tryParseHttpKey;
import project_sample.presentation.http.httpproblem : HttpProblemKind, writeHttpProblem;
import project_sample.presentation.http.read_material : writeMaterialRead;
import project_sample.domain.repositories.repository_material : MaterialKey;

// Inside an explicitly registered handler after authenticating the caller.
// service must use a caller/tenant-scoped repository; authorize is a
// non-null object/key-level policy bound to that caller.
MaterialKey key;
if (!tryParseHttpKey(req.params.get("id", ""), key)) {
    writeHttpProblem(res, HttpProblemKind.invalidFields);
    return;
}
writeMaterialRead(res, service, key, authorize);
```

Invalid input emits the existing 400 Problem Details contract with fixed code `request.invalid_fields`, without reflecting the key or invoking the read adapter. Valid input still requires authorization before lookup. No default route, authentication implementation, list operation, or writes are generated. The adapter does not validate the raw URI, provide tenant isolation or substitute for business validation.

CI checks all six key types, integer boundaries, invalid/alternate spellings, unchanged output, missing dependency, dangling symlink and no-overwrite migration, no automatic route registration, loopback HTTP calls on actual router parameters, and composition with the generated read adapter. Mutation routes remain blocked by [Foundation #96](https://github.com/UIMSolutions/uim-foundation/issues/96).

## Composite wire contract v1 (0.3.7d)

For a Foundation `TypedIdentifier` whose representation has 2–8 ordered fields of the supported scalar types, the same `tryParseHttpKey` overload decodes a single segment:

```text
v1~0001~0~12345678-1234-1234-1234-123456789abc
```

Here the model declares `plant:string, number:long, lot:UUID`, in that order. The prefix is literally `v1~`; there are exactly as many nonempty tokens as the model's identity fields. Tilde is URL-unreserved and excluded by all scalar codecs, so no escape layer is needed. Each token uses the unchanged scalar rules and 64-byte maximum. The segment cap is 522 bytes (3 + 8 × 64 + 7), checked before splitting. No field names, trimming, additional decoding, implicit numeric coercion or alternative versions are supported. Zero and nil remain syntactically valid components; business constraints and authorization are separate. A reordered token sequence is interpreted according to model order, not silently corrected; if types also match, it represents a different identity that must independently pass authorization.

`tryFormatHttpKey(key, ref string segment)` emits the canonical representation for an assigned composite typed key only if every component can round-trip through its scalar codec. Both parsing and formatting leave the output unchanged on rejection. Unassigned keys and text outside the resource-ID grammar cannot be formatted. The raw URI may have encoded unreserved characters normalized by the router; the canonical contract is for the decoded value. Do not rely on uniqueness of raw URL spellings for authorization or cache decisions.

New opted-in projects and `generate key` include the v1 overload. Existing canonical scalar-only key modules remain accepted by scalar endpoint generation. Composite endpoint generation requires the exact new module; no command rewrites an existing file. For an older project, preview `generate key --project sample --dry-run`, review the added overloads/tests against the local module, and manually integrate the update before generating the composite endpoint. Customized runtimes require manual review.

The [read endpoint generator](http-read-endpoint.md) reuses the same shared routing and authorization sequence for both key kinds. CI covers boundary values, 8-field maximum, failure atomicity, unsupported types, canonical formatting, invalid encodings, full-key authorization, scope separation and real loopback requests.
