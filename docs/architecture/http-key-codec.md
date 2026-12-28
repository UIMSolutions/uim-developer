# HTTP key codec (0.3.6f)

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

`tryParseHttpKey(T)(string segment, ref T result)` accepts 1–64 bytes, returns false for invalid input and leaves the previous result unchanged. Unsupported types fail to compile.

| Repository key | Accepted format | Rejected examples |
|---|---|---|
| `string` | Foundation resource ID: ASCII alphanumeric first character, followed by ASCII alphanumerics, dot, underscore or hyphen; case and leading zeros preserved | empty, leading punctuation, whitespace, slash, backslash, percent, Unicode |
| `int`, `long` | Canonical signed decimal within type range | plus sign, leading zeros except zero, negative zero, overflow, exponent |
| `uint`, `ulong` | Canonical unsigned decimal within type range | negative, plus sign, alternate spellings, overflow |
| `UUID` | Lowercase canonical 36-character hyphenated UUID | uppercase, compact, whitespace, malformed |

Examples: string `000123` stays `000123`; as a numeric key it is rejected. Signed minima and unsigned maxima are preserved without conversion to floating point. Nil UUID and numeric zero are syntactically valid; domain authorization and assignment rules remain separate. The conservative text grammar is intentionally not an arbitrary ERP text identifier grammar. To support Unicode, spaces or composite keys, design and review an explicit transport representation rather than relaxing this module.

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
