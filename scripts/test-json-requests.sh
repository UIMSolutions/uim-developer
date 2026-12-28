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
    key_module=source/project_migration/presentation/http/httpkey.d
    test ! -e "$key_module"
    "$cli" generate key --project migration --dry-run > "$work/key-preview"
    grep -Fq 'tryParseHttpKey' "$work/key-preview"
    test ! -e "$key_module"
    rc=0
    "$cli" generate key --project migration || rc=$?
    test "$rc" -eq 1
    test ! -e "$key_module"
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
    ln -s "$work/missing-key" "$key_module"
    rc=0
    "$cli" generate key --project migration || rc=$?
    test "$rc" -eq 1
    test -L "$key_module"
    test ! -e "$work/missing-key"
    rm "$key_module"
    "$cli" generate key --project migration
    cp "$key_module" "$work/original-key"
    rc=0
    "$cli" generate key --project migration || rc=$?
    test "$rc" -eq 1
    cmp "$key_module" "$work/original-key"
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
test -f "$http/httpkey.d"
if grep -Fq "httpkey" "$http/routes.d"; then exit 1; fi
"$cli" generate entity Warehouse --project request-sample --field code:string --field quantity:long
"$cli" generate json Warehouse --project request-sample --field code:string --field quantity:long
# Single-record read adapter: explicit projection and model identity.
"$cli" generate entity Stock --project request-sample --field code:string --field quantity:long --field secret:string
"$cli" generate metadata Stock --project request-sample --field code:string --field quantity:long --field secret:string --key code
model=metadata/entity_stock.json
"$cli" generate repository --model "$model" --project request-sample
"$cli" generate usecase --model "$model" --project request-sample
read_adapter="$http/read_stock.d"
"$cli" generate read --model "$model" --project request-sample --expose code --expose quantity --dry-run > "$work/read-preview"
grep -Fq 'encodeField(item.quantity)' "$work/read-preview"
if grep -Fq 'encodeField(item.secret)' "$work/read-preview"; then exit 1; fi
test ! -e "$read_adapter"
rc=0
"$cli" generate read --model "$model" --project request-sample || rc=$?
test "$rc" -eq 2
rc=0
"$cli" generate read --model "$model" --project request-sample --expose absent || rc=$?
test "$rc" -eq 2
rc=0
"$cli" generate read --model "$model" --project request-sample --expose code --expose code || rc=$?
test "$rc" -eq 2
rc=0
"$cli" generate read --model "$model" --project request-sample --expose code --key quantity || rc=$?
test "$rc" -eq 2
test ! -e "$read_adapter"
# Canonical preflight: neither modified dependencies nor symlinks are accepted.
cp "$http/jsoncore.d" "$work/original-core"
printf '\n// custom runtime\n' >> "$http/jsoncore.d"
rc=0
"$cli" generate read --model "$model" --project request-sample --expose code || rc=$?
test "$rc" -eq 1
test ! -e "$read_adapter"
cp "$work/original-core" "$http/jsoncore.d"
ln -s "$work/missing-read" "$read_adapter"
rc=0
"$cli" generate read --model "$model" --project request-sample --expose code || rc=$?
test "$rc" -eq 1
test -L "$read_adapter"
test ! -e "$work/missing-read"
rm "$read_adapter"
"$cli" generate read --model "$model" --project request-sample --expose code --expose quantity
cp "$read_adapter" "$work/original-read"
rc=0
"$cli" generate read --model "$model" --project request-sample --expose secret || rc=$?
test "$rc" -eq 1
cmp "$read_adapter" "$work/original-read"
cmp "$http/jsoncore.d" "$work/original-core"
if grep -Fq 'read_stock' "$http/routes.d"; then exit 1; fi

# Compile other repository key variants without introducing key parsing.
for spec in 'NumericStock long' 'UuidStock UUID'; do
    read -r name type <<< "$spec"
    "$cli" generate entity "$name" --project request-sample --field number:"$type"
    "$cli" generate repository "$name" --project request-sample --key number
    "$cli" generate usecase "$name" --project request-sample
    "$cli" generate read "$name" --project request-sample --field number:"$type" --key number --expose number
done
# Keep the fixture route out of generated production templates.
python3 - <<'PY'
from pathlib import Path
p = Path("source/project_request_sample/presentation/http/routes.d")
s = p.read_text()
anchor = "    return router;"
assert s.count(anchor) == 1
s = s.replace(anchor, '    router.post("/validation-test", &validationTest);\n'
    '    router.get("/problem-test/:kind", &applicationProblemTest);\n'
    '    router.get("/read-test/:mode", &readTest);\n'
    '    router.get("/key-test/:kind/:key", &keyTest);\n'
    '    router.get("/key-test/:kind", &keyTest);\n'
    '    router.get("/key-read/:key", &readTest);\n' + anchor)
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

// Test-only authenticated-policy seam; never generated into production routes.
private void readTest(HTTPServerRequest req, HTTPServerResponse res) {
    import project_request_sample.presentation.http.read_stock;
    import project_request_sample.domain.entities.entity_stock : Stock;
    import project_request_sample.domain.repositories.repository_stock : StockRepository;
    import project_request_sample.application.usecases.manage_stock : StockUseCases;

    final class ReadRepository : StockRepository {
        string mode;
        bool policyAllowed;
        uint lookups;
        this(string mode) { this.mode = mode; }
        Stock[] list() { assert(0, "Unexpected list"); }
        bool create(Stock item) { assert(0, "Unexpected mutation"); }
        bool update(Stock item) { assert(0, "Unexpected mutation"); }
        bool remove(string key) { assert(0, "Unexpected mutation"); }
        bool find(string key, out Stock item) {
            assert(policyAllowed && lookups == 0, "Lookup before permission or repeated lookup");
            ++lookups;
            if (mode == "repo-fail") throw new Exception("private repo diagnostic");
            if (mode == "missing") return false;
            item = Stock(key, long.max, "private value");
            if (mode == "wrong-key") item.code = "private wrong record";
            if (mode == "invalid-utf8") {
                // A public value must be valid UTF-8. Keep the key unchanged
                // for this case by constructing the requested key in the route.
                assert(key == "\\xff");
            }
            if (mode == "oversized") assert(key.length > 1_048_576);
            return true;
        }
    }

    auto mode = req.params.get("mode", "");
    string key = "A";
    if (!mode.length) {
        // Only the test-only /key-read/:key route omits mode.
        import project_request_sample.presentation.http.httpkey : tryParseHttpKey;
        import project_request_sample.presentation.http.httpproblem : writeHttpProblem, HttpProblemKind;
        if (!tryParseHttpKey(req.params.get("key", ""), key)) {
            writeHttpProblem(res, HttpProblemKind.invalidFields);
            return;
        }
    }
    auto repo = new ReadRepository(mode);
    auto service = new StockUseCases(repo);
    if (mode == "invalid-utf8") key = "\\xff";
    if (mode == "oversized") {
        auto chars = new char[1_048_577];
        chars[] = 'A';
        key = chars.idup;
    }
    StockReadPolicy policy = (string requested) {
        assert(requested == key);
        if (mode == "policy-fail") throw new Exception("private policy diagnostic");
        repo.policyAllowed = mode != "denied";
        return repo.policyAllowed;
    };
    if (mode == "null-policy") policy = null;
    if (mode == "null-service") service = null;
    writeStockRead(res, service, key, policy);
    if (mode == "denied" || mode == "null-policy" || mode == "null-service" || mode == "policy-fail")
        assert(repo.lookups == 0);
    else assert(repo.lookups == 1);
}

// Test only: exercise the exact decoded parameter supplied by URLRouter.
private void keyTest(HTTPServerRequest req, HTTPServerResponse res) {
    import project_request_sample.presentation.http.httpkey : tryParseHttpKey;
    import project_request_sample.presentation.http.httpproblem : writeHttpProblem, HttpProblemKind;
    import project_request_sample.domain.repositories.repository_stock : StockKey;
    import project_request_sample.domain.repositories.repository_numericstock : NumericStockKey;
    import project_request_sample.domain.repositories.repository_uuidstock : UuidStockKey;
    import std.conv : to;
    import std.uuid : UUID;
    import std.json : JSONValue;
    auto segment = req.params.get("key", "");
    void render(T)() {
        T key;
        if (!tryParseHttpKey(segment, key)) {
            assert(key == T.init);
            writeHttpProblem(res, HttpProblemKind.invalidFields);
            return;
        }
        static if (is(T == UUID)) auto canonical = key.toString();
        else auto canonical = key.to!string;
        // A test echo, not a production route.
        res.writeBody(JSONValue(["key": canonical]).toString(), "application/json");
    }
    switch (req.params.get("kind", "")) {
        case "text": render!StockKey(); break;
        case "int": render!int(); break;
        case "uint": render!uint(); break;
        case "long": render!NumericStockKey(); break;
        case "ulong": render!ulong(); break;
        case "uuid": render!UuidStockKey(); break;
        default: writeHttpProblem(res, HttpProblemKind.invalidFields); break;
    }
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

read_result() {
    local mode="$1" expected="$2" code="$3"
    local status
    status=$(curl --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' \
        "$url/read-test/$mode")
    test "$status" = "$expected"
    if test "$expected" = 200; then
        python3 - "$work/response" "$work/headers" <<'PY'
import json, sys
from pathlib import Path
assert json.loads(Path(sys.argv[1]).read_text()) == {"code":"A","quantity":"9223372036854775807"}
headers = Path(sys.argv[2]).read_text().lower().splitlines()
assert any(h.startswith("content-type: application/json") for h in headers)
assert "cache-control: no-store" in headers
assert "x-content-type-options: nosniff" in headers
PY
    else
        assert_problem "$expected" "$code"
    fi
}
read_result ok 200 ''
read_result denied 403 application.forbidden
read_result missing 404 application.not_found
read_result policy-fail 500 internal.error
read_result repo-fail 500 internal.error
read_result null-policy 500 internal.error
read_result null-service 500 internal.error
read_result wrong-key 500 internal.error
read_result invalid-utf8 500 internal.error
read_result oversized 500 internal.error
# Detect any test-only repository assertion or failed response that killed the server.
curl --max-time 5 -fsS "$url/health" >/dev/null

key_result() {
    local route="$1" expected="$2" canonical="$3"
    local status
    status=$(curl --path-as-is --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' \
        "$url/key-test/$route")
    test "$status" = "$expected"
    if test "$expected" = 200; then
        python3 -c 'import json,sys; assert json.load(open(sys.argv[1])) == {"key":sys.argv[2]}' "$work/response" "$canonical"
    else
        assert_problem "$expected" request.invalid_fields
    fi
}
key_result text/000123 200 000123
key_result text/Ab.C_d-9 200 Ab.C_d-9
key_result text/%41 200 A
key_result text 400 ''
key_result text/a%20b 400 ''
key_result text/A%25B 400 ''
key_result int/2147483647 200 2147483647
key_result int/-2147483648 200 -2147483648
key_result int/2147483648 400 ''
key_result uint/4294967295 200 4294967295
key_result uint/-1 400 ''
key_result long/9223372036854775807 200 9223372036854775807
key_result long/-9223372036854775808 200 -9223372036854775808
key_result long/9223372036854775808 400 ''
key_result long/01 400 ''
key_result long/-0 400 ''
key_result long/%2B1 400 ''
key_result ulong/18446744073709551615 200 18446744073709551615
key_result ulong/18446744073709551616 400 ''
key_result uuid/abcdef12-3456-7890-abcd-ef1234567890 200 abcdef12-3456-7890-abcd-ef1234567890
key_result uuid/ABCDEF12-3456-7890-ABCD-EF1234567890 400 ''
# URI normalization may reject a separator before the handler, or the codec
# rejects the decoded separator. Neither case may lead to a successful read.
for key in 'a%2Fb' 'a%252Fb' 'a%5Cb'; do
    status=$(curl --path-as-is --max-time 10 -sS -o "$work/response" -w '%{http_code}' "$url/key-read/$key")
    case "$status" in 400|404) ;; *) echo "Unexpected status $status for encoded separator" >&2; exit 1 ;; esac
done
# Composition with the read adapter: typed key is used for policy and repository.
status=$(curl --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' "$url/key-read/000123")
test "$status" = 200
python3 -c 'import json,sys; assert json.load(open(sys.argv[1])) == {"code":"000123","quantity":"9223372036854775807"}' "$work/response"
status=$(curl --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' "$url/key-read/a%20b")
test "$status" = 400
assert_problem 400 request.invalid_fields
curl --max-time 5 -fsS "$url/health" >/dev/null
