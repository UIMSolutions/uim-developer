# HTTP request validation (0.3.6c)

The optional request boundary for generated vibe.d services imports Foundation 0.3.0's `uim.foundation.json.codec.tryParseDocument`. The Phobos JSON field codec from 0.3.6b remains unchanged. No mandatory dependency or change to existing project templates is introduced.

## Generate a project

```sh
uim new service sample --json-requests
uim new webapp sample-web --json-requests
uim new neko-app sample-neko --database sqlite --json-requests
```

This adds `dependency "uim-foundation:json" version="0.3.0"` to the new manifest and renders `presentation/http/jsonrequest.d` and the optional error adapter `presentation/http/httpproblem.d`. Existing projects can explicitly add that exact dependency line to their existing `dub.sdl`, then use `uim generate request --project sample`. The command never edits manifests or replaces existing files; `--dry-run` only previews the dependency and code. Use trusted existing project paths as with the other generators. Cache/mirror the pinned dependency for disconnected builds.

## HTTP boundary

`readJsonRequest(req, output, maxBytes, maxDepth)` validates raw body bytes before parsing, independently of Content-Length. Default ceilings are 1 MiB and 64 container levels; callers can only reduce them. Content-Length provides an early rejection hint. The body stream is read incrementally with bounded storage, including chunked input; UTF-8 and depth are checked by Foundation before parsing. Only JSON objects are accepted. Media type is case-insensitive `application/json` with optional UTF-8 charset; other parameters, content encodings except identity and other JSON-derived media types are rejected intentionally.

Call once, before `req.json`, `req.form` or any other body consumer. The generated codec can be applied without changing output on failure:

```d
import project_sample.presentation.http.jsonrequest;
import project_sample.presentation.http.httpproblem : writeJsonRequestProblem;
import project_sample.presentation.http.json_warehouse;
import project_sample.domain.entities.entity_warehouse : Warehouse;

Warehouse input;
auto status = decodeJsonRequest!decodeWarehouse(req, input);
if (writeJsonRequestProblem(res, status))
    return; // Never call the use case on failure.
// Pass input to the application use case only after authorization.
```

The status enum separates unsupported media type, excessive body size, invalid framing, read failure, invalid JSON and invalid fields. Model codecs are side-effect-free transport decoders; their exception text is not returned. No routes are registered, no domain validation or authentication is added, and [HTTP error mapping](http-problem-mapping.md) is a separate presentation adapter. The HTTP server still owns HTTP framing, transport byte/header/time limits and connection management. A rejected body may be unread or partially read; rely on the server's connection processing, and enforce independent gateway/server request and timeout limits for production.

Foundation 0.3.0's parser uses Phobos' default JSON grammar and does not guarantee rejection of duplicate member names (including escaped equivalents). This phase is not a full strict JSON security boundary for ambiguous input; do not activate mutation/authorization-sensitive routes until a strict parser contract is verified and duplicate handling is resolved. No second JSON parser is introduced here. SysTime/Decimal and automatic REST controllers remain separate milestones.

CI builds and tests the opt-in module with DMD and LDC and uses an explicitly temporary, test-only HTTP endpoint to verify content-type, UTF-8, document depth, exact body limits, chunked input, strict model fields and unchanged output on failures; existing template integration tests remain unchanged.
