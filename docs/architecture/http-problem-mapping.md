# HTTP error mapping (0.3.6d)

The opt-in HTTP runtime now includes `presentation/http/httpproblem.d`. It composes with the generated `jsonrequest.d` and uses Foundation 0.3.0's transport-neutral `ErrorInfo`/`ErrorCategory` and `serializeDocument`. Framework 26.12.4's `writeError` serializes a caller-supplied message into a different envelope; it is not used for this deliberately allowlisted contract. No additional runtime dependency or default template change.

## Generate and migrate

```sh
uim new service sample --json-requests
# Or in an earlier opted-in generated project:
uim generate problem --project sample --dry-run
uim generate problem --project sample
```

The existing-project command requires the canonical 0.3.6c request module and its pinned Foundation JSON dependency. It refuses to overwrite a target or read through symlinks. It never edits the manifest, request module or routes. Custom runtimes require manual review; use a trusted local project without concurrent filesystem changes.

## Public error contract

Responses follow the RFC 9457 Problem Details format with media type `application/problem+json`, `type: "about:blank"`, fixed HTTP status title, numeric `status` matching the HTTP response and a stable local `code` extension. They set `Cache-Control: no-store` and `X-Content-Type-Options: nosniff`. No `detail`, `instance`, exception message, raw URL, entire error object, request data, domain error code or severity is serialized.

| Input | HTTP | Public code |
|---|---:|---|
| Unsupported media type | 415 | request.unsupported_media_type |
| Too large | 413 | request.too_large |
| Invalid framing | 400 | request.invalid_framing |
| Read failed | 400 | request.body_read_failed |
| Invalid JSON | 400 | request.invalid_json |
| Invalid fields | 400 | request.invalid_fields |
| Domain validation | 422 | application.validation |
| Not found | 404 | application.not_found |
| Conflict | 409 | application.conflict |
| Permission denied | 403 | application.forbidden |
| Unavailable | 503 | application.unavailable |
| Internal, unspecified or missing error | 500 | internal.error |

The request-field error remains 400, preserving the previous test contract; business validation is distinguished as 422. A permission category means forbidden, not an authentication challenge. Authentication and 401 handling remain separate. Only explicitly categorized, domain-safe outcomes may be passed to the application mapper; callers own disclosure policy for whether a particular 403/404 is appropriate. Unknown enum values fail closed to a generic 500.

```d
auto status = decodeJsonRequest!decodeWarehouse(req, input);
if (writeJsonRequestProblem(res, status))
    return;
// No response has been written on success.
```

Call only before committing the response. `writeHttpProblem(res, HttpProblemKind.conflict)` permits explicit mapping of existing entity-specific ChangeResult values; `writeApplicationProblem(res, errorInfo)` maps only Foundation error category, never its original message/code. Infrastructure failures may be explicitly mapped to internalError by a surrounding handler; this module does not catch arbitrary exceptions, register routes or implement authorization. Telemetry remains separate. HTTP errors generated before dispatch by vibe.d are outside this helper.

**Security gate:** Issue #47 (strict unique-member JSON parser) remains open. This adapter does not fix that parser limitation or activate mutation or authorization-sensitive routes.

Both compiler matrices exercise real HTTP responses through temporary test-only routes, checking exact status, media type, headers, four-member body, public code and non-disclosure. The default generated projects and existing request-validation regressions remain covered.
