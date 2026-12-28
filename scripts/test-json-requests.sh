#!/usr/bin/env bash
set -euo pipefail
cli="$(realpath "$1")"
compiler="$2"
work="$(mktemp -d)"
pid=
cleanup() {
    if test -n "$pid"; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT
cd "$work"
# Default templates remain dependency-neutral; existing projects explicitly opt in.
"$cli" new service migration
(
    cd migration
    if grep -Fq 'uim-foundation:json' dub.sdl; then exit 1; fi
    target=source/project_migration/presentation/http/jsonrequest.d
    test ! -e "$target"
    problem=source/project_migration/presentation/http/httpproblem.d
    test ! -e "$problem"
    "$cli" generate problem --project migration --dry-run > "$work/problem-preview"
    test ! -e "$problem"
    rc=0
    "$cli" generate problem --project migration || rc=$?
    test "$rc" -eq 1
    test ! -e "$problem"
    "$cli" generate request --project migration --dry-run > "$work/preview"
    grep -Fq 'uim-foundation:json' "$work/preview"
    test ! -e "$target"
    cp dub.sdl "$work/original-manifest"
    rc=0
    "$cli" generate request --project migration || rc=$?
    test "$rc" -eq 1
    test ! -e "$target"
    cmp dub.sdl "$work/original-manifest"
    printf '\ndependency "uim-foundation:json" version="0.3.0"\n' >> dub.sdl
    cp dub.sdl "$work/opted-in-manifest"
    rc=0
    "$cli" generate problem --project migration || rc=$?
    test "$rc" -eq 1
    test ! -e "$problem"
    "$cli" generate request --project migration
    cp "$target" "$work/original-request"
    rc=0
    "$cli" generate request --project migration || rc=$?
    test "$rc" -eq 1
    cmp "$target" "$work/original-request"
    cmp dub.sdl "$work/opted-in-manifest"
    # Canonical request runtime required before creating a problem adapter.
    printf '\n// custom runtime\n' >> "$target"
    rc=0
    "$cli" generate problem --project migration || rc=$?
    test "$rc" -eq 1
    test ! -e "$problem"
    cp "$work/original-request" "$target"
    ln -s "$work/missing-problem" "$problem"
    rc=0
    "$cli" generate problem --project migration || rc=$?
    test "$rc" -eq 1
    test -L "$problem"
    test ! -e "$work/missing-problem"
    rm "$problem"
    "$cli" generate problem --project migration
    cp "$problem" "$work/original-problem"
    rc=0
    "$cli" generate problem --project migration || rc=$?
    test "$rc" -eq 1
    cmp "$problem" "$work/original-problem"
    cmp "$target" "$work/original-request"
    cmp dub.sdl "$work/opted-in-manifest"
)
"$cli" new service request-sample --json-requests --dry-run
test ! -e request-sample
"$cli" new service request-sample --json-requests
cd request-sample
grep -Fxq 'dependency "uim-foundation:json" version="0.3.0"' dub.sdl
http=source/project_request_sample/presentation/http
test -f "$http/jsonrequest.d"
test -f "$http/httpproblem.d"
"$cli" generate entity Warehouse --project request-sample --field code:string --field quantity:long
"$cli" generate json Warehouse --project request-sample --field code:string --field quantity:long
# Keep the fixture route out of generated production templates.
python3 - <<'PY'
from pathlib import Path
p = Path("source/project_request_sample/presentation/http/routes.d")
s = p.read_text()
anchor = "    return router;"
assert s.count(anchor) == 1
s = s.replace(anchor, '    router.post("/validation-test", &validationTest);\n'
    '    router.get("/problem-test/:kind", &applicationProblemTest);\n' + anchor)
s += '''
private void validationTest(HTTPServerRequest req, HTTPServerResponse res) {
    import project_request_sample.presentation.http.jsonrequest;
    import project_request_sample.presentation.http.httpproblem;
    import project_request_sample.presentation.http.json_warehouse;
    import project_request_sample.domain.entities.entity_warehouse : Warehouse;
    Warehouse value = Warehouse("unchanged", 0);
    auto status = decodeJsonRequest!decodeWarehouse(req, value, 64, 3);
    if (writeJsonRequestProblem(res, status)) {
        assert(value == Warehouse("unchanged", 0));
        return;
    }
    assert(status == JsonRequestStatus.ok);
    res.writeBody(encodeWarehouse(value).toString(), "application/json");
}

// Test-only failure responses; no domain mutation or auth implementation.
private void applicationProblemTest(HTTPServerRequest req, HTTPServerResponse res) {
    import project_request_sample.presentation.http.httpproblem;
    import uim.foundation.errors.error : ErrorInfo, ErrorCode, ErrorCategory, Severity;
    auto kind = req.params.get("kind", "");
    if (kind == "unassigned") {
        writeApplicationProblem(res, ErrorInfo.init);
        return;
    }
    ErrorCategory category;
    switch (kind) {
        case "validation": category = ErrorCategory.validation; break;
        case "not-found": category = ErrorCategory.notFound; break;
        case "conflict": category = ErrorCategory.conflict; break;
        case "permission": category = ErrorCategory.permission; break;
        case "unavailable": category = ErrorCategory.unavailable; break;
        case "internal": category = ErrorCategory.internal; break;
        default: category = ErrorCategory.unspecified; break;
    }
    writeApplicationProblem(res, ErrorInfo(ErrorCode("private.customer.secret"),
        "private database exception and payload", category, Severity.critical));
}
'''
p.write_text(s)
PY
dub build --compiler="$compiler"
dub test --compiler="$compiler"
UIM_PORT=18089 ./build/service > "$work/server.log" 2>&1 &
pid=$!
url=http://127.0.0.1:18089
for i in $(seq 1 30); do
    if curl --max-time 2 -fsS "$url/health" >/dev/null; then break; fi
    sleep 1
done
curl --max-time 5 -fsS "$url/health" >/dev/null
assert_problem() {
    local expected="$1"
    local code="$2"
    python3 - "$work/response" "$work/headers" "$expected" "$code" <<'PY'
import json, sys
from pathlib import Path
body = json.loads(Path(sys.argv[1]).read_text())
headers = Path(sys.argv[2]).read_text().lower().splitlines()
status = int(sys.argv[3])
titles = {400:"Bad Request",403:"Forbidden",404:"Not Found",409:"Conflict",
          413:"Content Too Large",415:"Unsupported Media Type",422:"Unprocessable Content",
          500:"Internal Server Error",503:"Service Unavailable"}
assert set(body) == {"type", "title", "status", "code"}, body
assert body["type"] == "about:blank" and body["status"] == status, body
assert body["title"] == titles[status], body
if sys.argv[4]:
    assert body["code"] == sys.argv[4], body
else:
    assert body["code"] in {400:{"request.invalid_framing","request.body_read_failed",
        "request.invalid_json","request.invalid_fields"},
        413:{"request.too_large"},415:{"request.unsupported_media_type"}}[status], body
assert any(h.startswith("content-type: application/problem+json") for h in headers), headers
assert "cache-control: no-store" in headers, headers
assert "x-content-type-options: nosniff" in headers, headers
assert "private" not in str(body) and "critical" not in str(body)
PY
}
expect() {
    local expected="$1"
    shift
    local status
    status=$(curl --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' \
        -H 'Expect:' "$@" "$url/validation-test")
    if test "$status" != "$expected"; then
        printf 'Expected HTTP %s, got %s\n' "$expected" "$status" >&2
        cat "$work/response" >&2
        return 1
    fi
    if test "$status" != 200; then assert_problem "$status" ""; fi
}
valid='{"code":"A","quantity":"9223372036854775807"}'
expect 200 -H 'Content-Type: application/json' --data-binary "$valid"
python3 -c 'import json,sys; assert json.load(open(sys.argv[1])) == {"code":"A","quantity":"9223372036854775807"}' "$work/response"
expect 200 -H 'Content-Type: Application/JSON; charset="UTF-8"' --data-binary "$valid"
expect 200 -H 'Content-Type: application/json' -H 'Content-Encoding: identity' --data-binary "$valid"
expect 415 -H 'Content-Type: text/plain' --data-binary "$valid"
expect 415 -H 'Content-Type:' --data-binary "$valid"
expect 415 -H 'Content-Type: application/json; charset=utf-16' --data-binary "$valid"
expect 415 -H 'Content-Type: application/json; charset=utf-8; charset=utf-8' --data-binary "$valid"
expect 415 -H 'Content-Type: application/json' -H 'Content-Encoding: gzip' --data-binary "$valid"
expect 400 -H 'Content-Type: application/json' --data-binary '{'
assert_problem 400 request.invalid_json
expect 400 -H 'Content-Type: application/json' --data-binary ''
expect 400 -H 'Content-Type: application/json' --data-binary '[]'
expect 400 -H 'Content-Type: application/json' --data-binary '{"code":"A","quantity":1}'
assert_problem 400 request.invalid_fields
expect 400 -H 'Content-Type: application/json' --data-binary '{"code":"A","quantity":"1","extra":0}'
expect 400 -H 'Content-Type: application/json' --data-binary '{"code":{"x":{"y":{"z":0}}},"quantity":"1"}'
expect 400 -H 'Content-Type: application/json' --data-binary '{"code":"A","quantity":"9223372036854775808"}'
printf '{"code":"\377","quantity":"1"}' > "$work/bad-utf8"
expect 400 -H 'Content-Type: application/json' --data-binary "@$work/bad-utf8"
python3 - "$work" "$valid" <<'PY'
from pathlib import Path
import sys
root, valid = Path(sys.argv[1]), sys.argv[2].encode()
assert len(valid) < 64
(root / "exact").write_bytes(valid.ljust(64))
(root / "large").write_bytes(valid.ljust(65))
PY
expect 200 -H 'Content-Type: application/json' --data-binary "@$work/exact"
expect 413 -H 'Content-Type: application/json' --data-binary "@$work/large"
expect 200 -H 'Content-Type: application/json' -H 'Transfer-Encoding: chunked' --data-binary "@$work/exact"
expect 413 -H 'Content-Type: application/json' -H 'Transfer-Encoding: chunked' --data-binary "@$work/large"

app_problem() {
    local kind="$1" expected="$2" code="$3"
    local status
    status=$(curl --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' \
        "$url/problem-test/$kind")
    test "$status" = "$expected"
    assert_problem "$expected" "$code"
}
app_problem validation 422 application.validation
app_problem not-found 404 application.not_found
app_problem conflict 409 application.conflict
app_problem permission 403 application.forbidden
app_problem unavailable 503 application.unavailable
app_problem internal 500 internal.error
app_problem unspecified 500 internal.error
app_problem unassigned 500 internal.error
