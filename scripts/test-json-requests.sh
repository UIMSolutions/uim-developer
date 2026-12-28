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
    "$cli" generate request --project migration
    cp "$target" "$work/original-request"
    rc=0
    "$cli" generate request --project migration || rc=$?
    test "$rc" -eq 1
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
"$cli" generate entity Warehouse --project request-sample --field code:string --field quantity:long
"$cli" generate json Warehouse --project request-sample --field code:string --field quantity:long
# Keep the fixture route out of generated production templates.
python3 - <<'PY'
from pathlib import Path
p = Path("source/project_request_sample/presentation/http/routes.d")
s = p.read_text()
anchor = "    return router;"
assert s.count(anchor) == 1
s = s.replace(anchor, '    router.post("/validation-test", &validationTest);\n' + anchor)
s += '''
private void validationTest(HTTPServerRequest req, HTTPServerResponse res) {
    import project_request_sample.presentation.http.jsonrequest;
    import project_request_sample.presentation.http.json_warehouse;
    import project_request_sample.domain.entities.entity_warehouse : Warehouse;
    Warehouse value = Warehouse("unchanged", 0);
    auto status = decodeJsonRequest!decodeWarehouse(req, value, 64, 3);
    if (status == JsonRequestStatus.ok) {
        res.writeBody(encodeWarehouse(value).toString(), "application/json");
        return;
    }
    assert(value == Warehouse("unchanged", 0));
    final switch (status) {
        case JsonRequestStatus.ok: assert(0);
        case JsonRequestStatus.unsupportedMediaType: res.statusCode = 415; break;
        case JsonRequestStatus.tooLarge: res.statusCode = 413; break;
        case JsonRequestStatus.invalidFraming:
        case JsonRequestStatus.bodyReadFailed:
        case JsonRequestStatus.invalidJson:
        case JsonRequestStatus.invalidFields: res.statusCode = 400; break;
    }
    res.writeBody("rejected", "text/plain");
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
expect() {
    local expected="$1"
    shift
    local status
    status=$(curl --max-time 10 -sS -o "$work/response" -w '%{http_code}' \
        -H 'Expect:' "$@" "$url/validation-test")
    if test "$status" != "$expected"; then
        printf 'Expected HTTP %s, got %s\n' "$expected" "$status" >&2
        cat "$work/response" >&2
        return 1
    fi
    if test "$status" != 200; then grep -Fxq rejected "$work/response"; fi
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
expect 400 -H 'Content-Type: application/json' --data-binary ''
expect 400 -H 'Content-Type: application/json' --data-binary '[]'
expect 400 -H 'Content-Type: application/json' --data-binary '{"code":"A","quantity":1}'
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
