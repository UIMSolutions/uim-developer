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
# Endpoint generator must require the exact existing read projection.
endpoint_core="$http/httpreadendpoint.d"
endpoint="$http/readendpoint_stock.d"
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --expose quantity --dry-run > "$work/endpoint-preview"
grep -Fq 'registerStockReadEndpoint' "$work/endpoint-preview"
test ! -e "$endpoint_core"
test ! -e "$endpoint"
rc=0
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --expose quantity || rc=$?
test "$rc" -eq 1
test ! -e "$endpoint_core"
test ! -e "$endpoint"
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

# A different allowlist, modified key module or symlink must not create either file.
rc=0
"$cli" generate read-endpoint --model "$model" --project request-sample || rc=$?
test "$rc" -eq 2
rc=0
"$cli" generate read-endpoint --model "$model" --project request-sample --expose secret || rc=$?
test "$rc" -eq 1
rc=0
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --key quantity || rc=$?
test "$rc" -eq 2
test ! -e "$endpoint_core"
test ! -e "$endpoint"
cp "$http/httpkey.d" "$work/original-key-runtime"
printf '\n// custom runtime\n' >> "$http/httpkey.d"
rc=0
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --expose quantity || rc=$?
test "$rc" -eq 1
test ! -e "$endpoint_core"
test ! -e "$endpoint"
cp "$work/original-key-runtime" "$http/httpkey.d"
ln -s "$work/absent-endpoint-core" "$endpoint_core"
rc=0
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --expose quantity || rc=$?
test "$rc" -eq 1
test -L "$endpoint_core"
test ! -e "$work/absent-endpoint-core"
test ! -e "$endpoint"
rm "$endpoint_core"
ln -s "$work/absent-endpoint" "$endpoint"
rc=0
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --expose quantity || rc=$?
test "$rc" -eq 1
test -L "$endpoint"
test ! -e "$work/absent-endpoint"
test ! -e "$endpoint_core"
rm "$endpoint"
cp "$http/routes.d" "$work/original-routes"
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --expose quantity
cp "$endpoint_core" "$work/original-endpoint-core"
cp "$endpoint" "$work/original-endpoint"
rc=0
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --expose quantity || rc=$?
test "$rc" -eq 1
cmp "$endpoint" "$work/original-endpoint"
cmp "$endpoint_core" "$work/original-endpoint-core"
cmp "$read_adapter" "$work/original-read"
cmp "$http/routes.d" "$work/original-routes"
cmp "$http/httpkey.d" "$work/original-key-runtime"

# Compile other repository key variants with the same shared endpoint runtime.
for spec in 'NumericStock long' 'UuidStock UUID'; do
    read -r name type <<< "$spec"
    "$cli" generate entity "$name" --project request-sample --field number:"$type"
    "$cli" generate repository "$name" --project request-sample --key number
    "$cli" generate usecase "$name" --project request-sample
    "$cli" generate read "$name" --project request-sample --field number:"$type" --key number --expose number
    if test "$name" = NumericStock; then
        printf '\n// custom endpoint runtime\n' >> "$endpoint_core"
        rc=0
        "$cli" generate read-endpoint "$name" --project request-sample --field number:"$type" --key number --expose number || rc=$?
        test "$rc" -eq 1
        test ! -e "$http/readendpoint_numericstock.d"
        cp "$work/original-endpoint-core" "$endpoint_core"
    fi
    "$cli" generate read-endpoint "$name" --project request-sample --field number:"$type" --key number --expose number
    cmp "$endpoint_core" "$work/original-endpoint-core"
done
test -f "$http/readendpoint_numericstock.d"
test -f "$http/readendpoint_uuidstock.d"
cmp "$http/routes.d" "$work/original-routes"
# Composite read adapter and endpoint: typed key, exact projection, explicit registration.
composite_fields=(--field plant:string --field number:long --field lot:UUID --field quantity:long --field secret:string)
"$cli" generate entity CompositeStock --project request-sample "${composite_fields[@]}"
"$cli" generate metadata CompositeStock --project request-sample "${composite_fields[@]}" --keys plant,number,lot
composite_model=metadata/entity_compositestock.json
composite_read="$http/read_compositestock.d"
composite_port=source/project_request_sample/domain/repositories/repository_compositestock.d
"$cli" generate repository --model "$composite_model" --project request-sample
"$cli" generate usecase --model "$composite_model" --project request-sample
"$cli" generate read --model "$composite_model" --project request-sample --expose plant --expose quantity --dry-run > "$work/composite-preview"
"$cli" generate read CompositeStock --project request-sample "${composite_fields[@]}" --keys plant,number,lot --expose plant --expose quantity --dry-run > "$work/composite-manual"
cmp "$work/composite-preview" "$work/composite-manual"
grep -Fq 'keyOfCompositeStock(item) == key' "$work/composite-preview"
if grep -Eq 'encodeField\(item\.(secret|lot|number)\)' "$work/composite-preview"; then exit 1; fi
test ! -e "$composite_read"
reject_composite_read() {
    local rc=0
    "$cli" generate "$@" || rc=$?
    test "$rc" -eq 2
    test ! -e "$composite_read"
}
reject_composite_read read --model "$composite_model" --project request-sample
reject_composite_read read --model "$composite_model" --project request-sample --expose plant --key plant --dry-run
reject_composite_read read CompositeStock --project request-sample "${composite_fields[@]}" --keys number,plant,lot --expose plant --dry-run
reject_composite_read read-endpoint CompositeStock --project request-sample "${composite_fields[@]}" --keys number,plant,lot --expose plant --dry-run
rc=0
"$cli" generate read-endpoint --model "$composite_model" --project request-sample --expose plant || rc=$?
test "$rc" -eq 1
test ! -e "$http/readendpoint_compositestock.d"
cp "$composite_port" "$work/original-composite-port"
printf '\n// modified composite port\n' >> "$composite_port"
rc=0
"$cli" generate read --model "$composite_model" --project request-sample --expose plant || rc=$?
test "$rc" -eq 1
test ! -e "$composite_read"
cp "$work/original-composite-port" "$composite_port"
ln -s "$work/missing-composite-read" "$composite_read"
rc=0
"$cli" generate read --model "$composite_model" --project request-sample --expose plant || rc=$?
test "$rc" -eq 1
test -L "$composite_read"
test ! -e "$work/missing-composite-read"
rm "$composite_read"
"$cli" generate read --model "$composite_model" --project request-sample --expose plant --expose quantity
cp "$composite_read" "$work/original-composite-read"
rc=0
"$cli" generate read --model "$composite_model" --project request-sample --expose secret || rc=$?
test "$rc" -eq 1
cmp "$work/original-composite-read" "$composite_read"
cmp "$work/original-composite-port" "$composite_port"
cmp "$http/routes.d" "$work/original-routes"
cmp "$http/httpreadendpoint.d" "$work/original-endpoint-core"
cmp "$http/jsoncore.d" "$work/original-core"
# Composite endpoint uses the same canonical core and key runtime without rewriting.
composite_endpoint="$http/readendpoint_compositestock.d"
"$cli" generate read-endpoint --model "$composite_model" --project request-sample --expose plant --expose quantity --dry-run > "$work/composite-endpoint-preview"
"$cli" generate read-endpoint CompositeStock --project request-sample "${composite_fields[@]}" --keys plant,number,lot --expose plant --expose quantity --dry-run > "$work/composite-endpoint-manual"
cmp "$work/composite-endpoint-preview" "$work/composite-endpoint-manual"
grep -Fq 'registerCompositeStockReadEndpoint' "$work/composite-endpoint-preview"
test ! -e "$composite_endpoint"
rc=0
"$cli" generate read-endpoint --model "$composite_model" --project request-sample --expose plant || rc=$?
test "$rc" -eq 1
test ! -e "$composite_endpoint"
# Reconstruct the prior canonical scalar-only key module: compatible with
# scalar generation, but not sufficient for a composite endpoint.
python3 - "$http/httpkey.d" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
marker = "\n// Composite wire contract v1:"
assert s.count(marker) == 1
p.write_text(s.split(marker, 1)[0])
PY
rc=0
"$cli" generate read-endpoint --model "$composite_model" --project request-sample --expose plant --expose quantity || rc=$?
test "$rc" -eq 1
test ! -e "$composite_endpoint"
# An existing scalar endpoint may be generated from the legacy canonical
# key module and existing canonical core without an implicit upgrade.
rm "$endpoint"
"$cli" generate read-endpoint --model "$model" --project request-sample --expose code --expose quantity
cmp "$endpoint" "$work/original-endpoint"
cp "$work/original-key-runtime" "$http/httpkey.d"
ln -s "$work/missing-composite-endpoint" "$composite_endpoint"
rc=0
"$cli" generate read-endpoint --model "$composite_model" --project request-sample --expose plant --expose quantity || rc=$?
test "$rc" -eq 1
test -L "$composite_endpoint"
test ! -e "$work/missing-composite-endpoint"
rm "$composite_endpoint"
"$cli" generate read-endpoint --model "$composite_model" --project request-sample --expose plant --expose quantity
cp "$composite_endpoint" "$work/original-composite-endpoint"
rc=0
"$cli" generate read-endpoint --model "$composite_model" --project request-sample --expose plant --expose quantity || rc=$?
test "$rc" -eq 1
cmp "$composite_endpoint" "$work/original-composite-endpoint"
cmp "$http/httpkey.d" "$work/original-key-runtime"
cmp "$endpoint_core" "$work/original-endpoint-core"
cmp "$http/routes.d" "$work/original-routes"
# OpenAPI is a separate design artifact for exactly the canonical endpoint.
stock_api=docs/openapi_stock.json
composite_api=docs/openapi_compositestock.json
"$cli" generate openapi --model "$model" --project request-sample --expose code --expose quantity --route /endpoint-test/:id --dry-run > "$work/stock-api-preview"
"$cli" generate openapi Stock --project request-sample --field code:string --field quantity:long --field secret:string --key code --expose code --expose quantity --route /endpoint-test/:id --dry-run > "$work/stock-api-manual"
cmp "$work/stock-api-preview" "$work/stock-api-manual"
"$cli" generate openapi --model "$composite_model" --project request-sample --expose plant --expose quantity --route /composite-endpoint-test/:id --dry-run > "$work/composite-api-preview"
"$cli" generate openapi CompositeStock --project request-sample "${composite_fields[@]}" --keys plant,number,lot --expose plant --expose quantity --route /composite-endpoint-test/:id --dry-run > "$work/composite-api-manual"
cmp "$work/composite-api-preview" "$work/composite-api-manual"
test ! -e "$stock_api"
test ! -e "$composite_api"
reject_openapi() {
    local rc=0
    "$cli" generate openapi "$@" || rc=$?
    test "$rc" -eq 2
    test ! -e "$stock_api"
}
reject_openapi --model "$model" --project request-sample --expose code
reject_openapi --model "$model" --project request-sample --expose code --route /endpoint-test/{id} --dry-run
reject_openapi --model "$model" --project request-sample --expose code --route /endpoint-test/:id --key quantity
reject_openapi --model "$model" --project request-sample --expose code --route /endpoint-test/:id --route /other/:id
reject_openapi --model "$model" --project request-sample --expose code --expose code --route /endpoint-test/:id
reject_openapi --model "$model" --project request-sample --expose absent --route /endpoint-test/:id
rc=0
"$cli" generate openapi --model "$model" --project request-sample --expose secret --route /endpoint-test/:id || rc=$?
test "$rc" -eq 1
test ! -e "$stock_api"
# Refuse modified, absent and symlinked prerequisites and destination.
printf '\n// modified endpoint\n' >> "$endpoint"
rc=0
"$cli" generate openapi --model "$model" --project request-sample --expose code --expose quantity --route /endpoint-test/:id || rc=$?
test "$rc" -eq 1
test ! -e "$stock_api"
cp "$work/original-endpoint" "$endpoint"
mv "$endpoint" "$work/endpoint-backup"
rc=0
"$cli" generate openapi --model "$model" --project request-sample --expose code --expose quantity --route /endpoint-test/:id || rc=$?
test "$rc" -eq 1
test ! -e "$stock_api"
ln -s "$work/endpoint-backup" "$endpoint"
rc=0
"$cli" generate openapi --model "$model" --project request-sample --expose code --expose quantity --route /endpoint-test/:id || rc=$?
test "$rc" -eq 1
test ! -e "$stock_api"
rm "$endpoint"
mv "$work/endpoint-backup" "$endpoint"
ln -s "$work/absent-openapi" "$stock_api"
rc=0
"$cli" generate openapi --model "$model" --project request-sample --expose code --expose quantity --route /endpoint-test/:id || rc=$?
test "$rc" -eq 1
test -L "$stock_api"
test ! -e "$work/absent-openapi"
rm "$stock_api"
"$cli" generate openapi --model "$model" --project request-sample --expose code --expose quantity --route /endpoint-test/:id
"$cli" generate openapi --model "$composite_model" --project request-sample --expose plant --expose quantity --route /composite-endpoint-test/:id
cmp "$work/stock-api-preview" "$stock_api"
cmp "$work/composite-api-preview" "$composite_api"
rc=0
"$cli" generate openapi --model "$model" --project request-sample --expose code --expose quantity --route /other/:id || rc=$?
test "$rc" -eq 1
cmp "$work/stock-api-preview" "$stock_api"
cmp "$endpoint" "$work/original-endpoint"
cmp "$composite_endpoint" "$work/original-composite-endpoint"
cmp "$endpoint_core" "$work/original-endpoint-core"
cmp "$http/routes.d" "$work/original-routes"
python3 - "$stock_api" "$composite_api" <<'PY'
import json, re, sys
from pathlib import Path
for filename, route, fields, key in [
    (sys.argv[1], "/endpoint-test/{id}", {"code", "quantity"}, "000123"),
    (sys.argv[2], "/composite-endpoint-test/{id}", {"plant", "quantity"}, "v1~0001~0~12345678-1234-1234-1234-123456789abc")
]:
    doc = json.loads(Path(filename).read_text())
    assert doc["openapi"] == "3.1.0"
    assert set(doc["paths"]) == {route}
    assert set(doc["paths"][route]) == {"get"}
    op = doc["paths"][route]["get"]
    assert op["x-uim-requires-trusted-resolver"] is True
    assert "security" not in op and "securitySchemes" not in doc and "servers" not in doc
    assert "requestBody" not in op
    param, = op["parameters"]
    assert param["name"] == "id" and param["in"] == "path" and param["required"]
    assert param["schema"]["type"] == "string" and re.fullmatch(param["schema"]["pattern"], key)
    assert not re.fullmatch(param["schema"]["pattern"], key + "\n")
    assert set(op["responses"]) == {"200", "400", "403", "404", "500"}
    schema = op["responses"]["200"]["content"]["application/json"]["schema"]
    assert set(schema["required"]) == set(schema["properties"]) == fields
    assert schema["additionalProperties"] is False
    assert schema["properties"]["quantity"]["type"] == "string"
    assert "secret" not in Path(filename).read_text()
PY
# Project bundle: explicit groups, conflict rejection, independent projections,
# shared error components, canonical preflight and exclusive document writes.
bundle_api=docs/openapi.json
stock_group=(--endpoint "$model" --route /endpoint-test/:id --expose code --expose quantity)
composite_group=(--endpoint "$composite_model" --route /composite-endpoint-test/:id --expose plant --expose quantity)
"$cli" generate openapi-bundle --project request-sample "${stock_group[@]}" "${composite_group[@]}" --dry-run > "$work/bundle-preview"
"$cli" generate openapi-bundle --project request-sample "${composite_group[@]}" "${stock_group[@]}" --dry-run > "$work/bundle-reverse"
cmp "$work/bundle-preview" "$work/bundle-reverse"
test ! -e "$bundle_api"
reject_bundle() {
    local rc=0
    "$cli" generate openapi-bundle --project request-sample "$@" || rc=$?
    test "$rc" -eq 2
    test ! -e "$bundle_api"
}
reject_bundle --dry-run
reject_bundle --route /endpoint-test/:id "${stock_group[@]}"
reject_bundle "${stock_group[@]}" --project other
reject_bundle "${stock_group[@]}" --key code
reject_bundle "${stock_group[@]}" --expose code
reject_bundle "${stock_group[@]}" --route /other/:id
reject_bundle "${stock_group[@]}" --endpoint "$composite_model" --route /endpoint-test/:id --expose plant
reject_bundle "${stock_group[@]}" --endpoint "$composite_model" --route /ENDPOINT-TEST/:id --expose plant
reject_bundle "${stock_group[@]}" --endpoint "$model" --route /other/:id --expose code
reject_bundle "${stock_group[@]}" --endpoint "$composite_model" --route /other/:id
reject_bundle "${stock_group[@]}" --endpoint "$composite_model" --route /other/:id --expose absent
reject_bundle "${stock_group[@]}" --endpoint "$composite_model" --route /other/{id} --expose plant
reject_bundle "${stock_group[@]}" --endpoint "$stock_api" --route /other/:id --expose code
ln -s "$(realpath "$composite_model")" "$work/symlink-catalog"
reject_bundle "${stock_group[@]}" --endpoint "$work/symlink-catalog" --route /other/:id --expose plant
# A valid design preview is not permission to publish mismatched projections.
rc=0
"$cli" generate openapi-bundle --project request-sample "${stock_group[@]}" --endpoint "$composite_model" --route /composite-endpoint-test/:id --expose secret || rc=$?
test "$rc" -eq 1
test ! -e "$bundle_api"
# Reject the whole bundle even when only the last endpoint is absent or altered.
mv "$composite_endpoint" "$work/composite-endpoint-backup"
rc=0
"$cli" generate openapi-bundle --project request-sample "${stock_group[@]}" "${composite_group[@]}" || rc=$?
test "$rc" -eq 1
test ! -e "$bundle_api"
ln -s "$work/composite-endpoint-backup" "$composite_endpoint"
rc=0
"$cli" generate openapi-bundle --project request-sample "${stock_group[@]}" "${composite_group[@]}" || rc=$?
test "$rc" -eq 1
test ! -e "$bundle_api"
rm "$composite_endpoint"
mv "$work/composite-endpoint-backup" "$composite_endpoint"
printf '\n// modified endpoint\n' >> "$composite_endpoint"
rc=0
"$cli" generate openapi-bundle --project request-sample "${stock_group[@]}" "${composite_group[@]}" || rc=$?
test "$rc" -eq 1
test ! -e "$bundle_api"
cp "$work/original-composite-endpoint" "$composite_endpoint"
ln -s "$work/absent-bundle" "$bundle_api"
rc=0
"$cli" generate openapi-bundle --project request-sample "${stock_group[@]}" "${composite_group[@]}" || rc=$?
test "$rc" -eq 1
test -L "$bundle_api"
test ! -e "$work/absent-bundle"
rm "$bundle_api"
# The generator reads models and canonical D modules, never the existing
# individual OpenAPI documents. They need not be present.
mv "$stock_api" "$work/stock-api-backup"
mv "$composite_api" "$work/composite-api-backup"
"$cli" generate openapi-bundle --project request-sample "${stock_group[@]}" "${composite_group[@]}"
cmp "$work/bundle-preview" "$bundle_api"
test ! -e "$stock_api"
test ! -e "$composite_api"
mv "$work/stock-api-backup" "$stock_api"
mv "$work/composite-api-backup" "$composite_api"
rc=0
"$cli" generate openapi-bundle --project request-sample "${stock_group[@]}" || rc=$?
test "$rc" -eq 1
cmp "$work/bundle-preview" "$bundle_api"
cmp "$work/stock-api-preview" "$stock_api"
cmp "$work/composite-api-preview" "$composite_api"
cmp "$endpoint" "$work/original-endpoint"
cmp "$composite_endpoint" "$work/original-composite-endpoint"
cmp "$endpoint_core" "$work/original-endpoint-core"
cmp "$http/routes.d" "$work/original-routes"
python3 - "$bundle_api" "$stock_api" "$composite_api" <<'PY'
import json, sys
from pathlib import Path
bundle = json.loads(Path(sys.argv[1]).read_text())
assert bundle["openapi"] == "3.1.0"
assert set(bundle["paths"]) == {"/endpoint-test/{id}", "/composite-endpoint-test/{id}"}
assert set(bundle["components"]["schemas"]) == {"ReadStock","ReadCompositeStock","Problem400","Problem403","Problem404","Problem500"}
assert set(bundle["components"]["responses"]) == {"Problem400","Problem403","Problem404","Problem500"}
assert "security" not in bundle and "securitySchemes" not in bundle["components"] and "servers" not in bundle
assert "secret" not in Path(sys.argv[1]).read_text()
def resolve(value, depth=0):
    assert depth < 32
    if isinstance(value, dict):
        if "$ref" in value:
            assert set(value) == {"$ref"}
            prefix, components, section, name = value["$ref"].split("/")
            assert prefix == "#" and components == "components" and section in {"schemas", "responses"}
            return resolve(bundle["components"][section][name], depth+1)
        return {key: resolve(child, depth+1) for key, child in value.items()}
    if isinstance(value, list):
        return [resolve(child, depth+1) for child in value]
    return value
for filename in sys.argv[2:]:
    single = json.loads(Path(filename).read_text())
    path, = single["paths"]
    op = bundle["paths"][path]["get"]
    # Shared component references must resolve to the exact single contract.
    assert resolve(bundle["paths"][path]) == single["paths"][path]
    assert set(bundle["paths"][path]) == {"get"}
    assert op["x-uim-requires-trusted-resolver"] is True
    for status in ("400","403","404","500"):
        assert op["responses"][status] == {"$ref": "#/components/responses/Problem"+status}
    assert op["responses"]["200"]["content"]["application/json"]["schema"]["$ref"].startswith("#/components/schemas/Read")
PY

# Offline verification of the same contracts used by the live request checks.
"$cli" openapi verify "$stock_api" > "$work/verify-stock"
"$cli" openapi verify "$bundle_api" > "$work/verify-bundle"
"$cli" openapi compare "$stock_api" "$bundle_api" > "$work/compare-added"
"$cli" openapi compare "$bundle_api" "$work/bundle-reverse" > "$work/compare-identical"
rc=0
"$cli" openapi compare "$bundle_api" "$stock_api" > "$work/compare-removed" || rc=$?
test "$rc" -eq 1
"$cli" generate openapi --model "$model" --project request-sample --expose code --route /endpoint-test/:id --dry-run > "$work/narrow-projection"
rc=0
"$cli" openapi compare "$stock_api" "$work/narrow-projection" > "$work/compare-projection" || rc=$?
test "$rc" -eq 1
python3 - "$work" "$bundle_api" <<'PY'
import json, sys
from pathlib import Path
w = Path(sys.argv[1])
def report(name):
    return json.loads((w / name).read_text())
assert report("verify-stock") == {"profile":"uim-read-openapi-0.1","valid":True,"operations":1,"issues":[]}
assert report("verify-bundle")["operations"] == 2
assert report("compare-added")["changes"] == [
    {"path":"/composite-endpoint-test/{id}","code":"route_added","incompatible":False}]
assert report("compare-identical")["compatible"] and not report("compare-identical")["changes"]
assert report("compare-removed")["changes"] == [
    {"path":"/composite-endpoint-test/{id}","code":"route_removed","incompatible":True}]
assert report("compare-projection")["changes"] == [
    {"path":"/endpoint-test/{id}","code":"projection_changed","incompatible":True}]
raw = Path(sys.argv[2]).read_text()
# Preserve the generator's slash escaping (Phobos may escape slash).
def ref(old, new):
    for spelling in (old, old.replace("/", r"\/")):
        if spelling in raw:
            return raw.replace(spelling, new if spelling == old else new.replace("/", r"\/"), 1)
    raise AssertionError("reference not found: " + old)
mutations = {
    "duplicate": raw.replace('"openapi":', '"openapi":"3.1.0","openapi":', 1),
    "remote": ref("#/components/schemas/ReadStock", "https://example.invalid/schema"),
    "cycle": ref("#/components/schemas/Problem400", "#/components/responses/Problem400"),
    "auth": raw.replace('"x-uim-requires-trusted-resolver":true', '"x-uim-requires-trusted-resolver":false', 1),
    "pretty": json.dumps(json.loads(raw), indent=2),
    "deep": "[" * 33 + "0" + "]" * 33,
    "malformed": '{"bad":',
}
for name, text in mutations.items():
    assert text != raw
    (w / ("invalid-" + name)).write_text(text)
with (w / "invalid-large").open("wb") as f:
    f.truncate(8*1024*1024+1)
PY
ln -s "$(realpath "$bundle_api")" "$work/invalid-symlink"
for case_name in duplicate remote cycle auth pretty deep malformed large symlink missing; do
    rc=0
    "$cli" openapi verify "$work/invalid-$case_name" > "$work/invalid-report" || rc=$?
    test "$rc" -eq 2
    python3 - "$work/invalid-report" "$case_name" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
assert not doc["valid"] and doc["operations"] == 0
assert len(doc["issues"]) == 1 and doc["issues"][0]["input"] == "document"
expected = {
    "duplicate": ("noncanonical_json", "invalid_json"),
    "remote": ("unsupported_profile",), "cycle": ("unsupported_profile",),
    "auth": ("unsupported_profile",), "pretty": ("noncanonical_json",),
    "deep": ("invalid_json",), "malformed": ("invalid_json",),
    "large": ("input_limit",), "symlink": ("input_unreadable",), "missing": ("input_unreadable",)
}
assert doc["issues"][0]["code"] in expected[sys.argv[2]], doc
PY
done
rc=0
"$cli" openapi compare "$stock_api" "$work/invalid-remote" > "$work/compare-invalid" || rc=$?
test "$rc" -eq 2
python3 - "$work/compare-invalid" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
assert not doc["valid"] and doc["compatible"] is None and doc["changes"] == []
assert doc["issues"] == [{"input":"candidate","code":"unsupported_profile"}]
PY
cmp "$work/bundle-preview" "$bundle_api"
cmp "$work/stock-api-preview" "$stock_api"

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
    '    router.get("/composite-read-test/:mode", &compositeReadTest);\n'
    '    router.get("/key-test/:kind/:key", &keyTest);\n'
    '    router.get("/key-test/:kind", &keyTest);\n'
    '    router.get("/key-read/:key", &readTest);\n'
    '    installEndpointTests(router);\n'
    '    installCompositeEndpointTests(router);\n' + anchor)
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

// Test-only adapter seam: fixed already-parsed key and synthetic request scope.
// No client-controlled key parser or production authentication is introduced.
private void compositeReadTest(HTTPServerRequest req, HTTPServerResponse res) {
    import project_request_sample.presentation.http.read_compositestock;
    import project_request_sample.presentation.http.httpproblem;
    import project_request_sample.domain.entities.entity_compositestock : CompositeStock;
    import project_request_sample.domain.repositories.repository_compositestock;
    import project_request_sample.application.usecases.manage_compositestock : CompositeStockUseCases;
    import std.uuid : UUID;

    final class CompositeReadRepository : CompositeStockRepository {
        string mode, scopeName;
        CompositeStockIdentity expected;
        bool permitted;
        uint lookups;
        this(string mode, string scopeName, CompositeStockIdentity expected) {
            this.mode = mode;
            this.scopeName = scopeName;
            this.expected = expected;
        }
        CompositeStock[] list() { assert(0, "Unexpected list"); }
        bool create(CompositeStock item) { assert(0, "Unexpected mutation"); }
        bool update(CompositeStock item) { assert(0, "Unexpected mutation"); }
        bool remove(CompositeStockKey key) { assert(0, "Unexpected mutation"); }
        bool find(CompositeStockKey key, out CompositeStock item) {
            assert(permitted && lookups == 0 && key.isAssigned && key.value == expected, "Lookup before permission or with wrong key");
            ++lookups;
            if (mode == "repo-fail") throw new Exception("private repo diagnostic");
            if (mode == "missing") return false;
            auto parts = key.value;
            item = CompositeStock(parts.plant, parts.number, parts.lot, scopeName == "alice" ? long.max : 22, "private value");
            if (mode == "wrong-plant") item.plant = "private other plant";
            if (mode == "wrong-number") item.number = 1;
            if (mode == "wrong-lot") item.lot = UUID("12345678-1234-1234-1234-123456789abd");
            return true;
        }
    }

    auto mode = req.params.get("mode", "");
    auto principal = req.headers.get("X-Test-Principal", "");
    if (principal != "alice" && principal != "bob") {
        writeHttpProblem(res, HttpProblemKind.forbidden);
        return;
    }
    auto lot = UUID("12345678-1234-1234-1234-123456789abc");
    auto expected = CompositeStockIdentity("0001", 0, lot);
    auto key = mode == "unassigned" || mode == "unassigned-null" ? CompositeStockKey.init : CompositeStockKey.fromValue(expected);
    auto repo = new CompositeReadRepository(mode, principal, expected);
    auto service = new CompositeStockUseCases(repo);
    uint policyCalls;
    CompositeStockReadPolicy policy = (CompositeStockKey requested) {
        ++policyCalls;
        assert(requested == key && requested.isAssigned);
        auto parts = requested.value;
        assert(parts.plant == "0001" && parts.number == 0 && parts.lot == lot);
        if (mode == "policy-fail") throw new Exception("private policy diagnostic");
        repo.permitted = mode != "denied";
        return repo.permitted;
    };
    if (mode == "null-policy" || mode == "unassigned-null") policy = null;
    if (mode == "null-service") service = null;
    writeCompositeStockRead(res, service, key, policy);
    if (mode == "unassigned" || mode == "unassigned-null" || mode == "null-service" || mode == "null-policy") {
        assert(policyCalls == 0 && repo.lookups == 0);
    } else if (mode == "denied" || mode == "policy-fail") {
        assert(policyCalls == 1 && repo.lookups == 0);
    } else {
        assert(policyCalls == 1 && repo.lookups == 1);
    }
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

// Test only. The synthetic principal header is NOT production authentication.
private void installEndpointTests(URLRouter router) {
    import project_request_sample.presentation.http.readendpoint_stock;
    import project_request_sample.domain.entities.entity_stock : Stock;
    import project_request_sample.domain.repositories.repository_stock : StockRepository;
    import project_request_sample.application.usecases.manage_stock : StockUseCases;
    import std.exception : assertThrown;

    final class ScopedRepository : StockRepository {
        string principal, mode;
        bool permitted;
        uint lookups;
        this(string principal, string mode) { this.principal = principal; this.mode = mode; }
        Stock[] list() { assert(0, "Unexpected list"); }
        bool create(Stock item) { assert(0, "Unexpected mutation"); }
        bool update(Stock item) { assert(0, "Unexpected mutation"); }
        bool remove(string key) { assert(0, "Unexpected mutation"); }
        bool find(string key, out Stock item) {
            assert(permitted && lookups == 0, "Lookup before permission");
            ++lookups;
            if (mode == "repo-fail") throw new Exception("private repo diagnostic");
            if (mode == "missing") return false;
            item = Stock(key, principal == "alice" ? 11 : 22, "private value");
            if (mode == "wrong-key") item.code = "private wrong record";
            return true;
        }
    }

    StockReadResolver resolver = delegate bool(HTTPServerRequest req, out StockReadContext context) {
        auto principal = req.headers.get("X-Test-Principal", "");
        auto mode = req.headers.get("X-Test-Mode", "");
        if (mode == "resolver-fail") throw new Exception("private resolver diagnostic");
        if (principal != "alice" && principal != "bob") return false;
        // A fresh test-only scoped repository and policy, never shared across requests.
        auto repo = new ScopedRepository(principal, mode);
        if (mode != "null-service") context.service = new StockUseCases(repo);
        if (mode != "null-policy") context.authorize = (string key) {
            if (mode == "policy-fail") throw new Exception("private policy diagnostic");
            repo.permitted = key == "000123";
            return repo.permitted;
        };
        return mode != "deny-resolve";
    };

    // Invalid registration must not add a route or allow missing dependencies.
    assertThrown(registerStockReadEndpoint(null, "/endpoint-test/:id", resolver));
    assertThrown(registerStockReadEndpoint(router, "/endpoint-test/:id", null));
    foreach (path; ["/endpoint-test/*", "/endpoint-test/:other", "/:id",
        "/endpoint-test/:tenant/:id", "/endpoint-test/../:id", "/endpoint-test/%41/:id"]) {
        assertThrown(registerStockReadEndpoint(router, path, resolver));
    }
    registerStockReadEndpoint(router, "/endpoint-test/:id", resolver);
}

private void installCompositeEndpointTests(URLRouter router) {
    import project_request_sample.presentation.http.readendpoint_compositestock;
    import project_request_sample.presentation.http.httpkey : tryFormatHttpKey;
    import project_request_sample.domain.entities.entity_compositestock : CompositeStock;
    import project_request_sample.domain.repositories.repository_compositestock;
    import project_request_sample.application.usecases.manage_compositestock : CompositeStockUseCases;
    import std.uuid : UUID;

    final class ScopedCompositeRepository : CompositeStockRepository {
        string principal, mode;
        CompositeStockIdentity expected;
        bool permitted;
        uint lookups;
        this(string principal, string mode, CompositeStockIdentity expected) {
            this.principal = principal;
            this.mode = mode;
            this.expected = expected;
        }
        CompositeStock[] list() { assert(0, "Unexpected list"); }
        bool create(CompositeStock item) { assert(0, "Unexpected mutation"); }
        bool update(CompositeStock item) { assert(0, "Unexpected mutation"); }
        bool remove(CompositeStockKey key) { assert(0, "Unexpected mutation"); }
        bool find(CompositeStockKey key, out CompositeStock item) {
            assert(permitted && lookups == 0 && key.isAssigned && key.value == expected);
            ++lookups;
            if (mode == "repo-fail") throw new Exception("private repo diagnostic");
            if (mode == "missing") return false;
            item = CompositeStock(expected.plant, expected.number, expected.lot,
                principal == "alice" ? 11 : 22, "private value");
            if (mode == "wrong-plant") item.plant = "private other plant";
            if (mode == "wrong-number") item.number = 1;
            if (mode == "wrong-lot") item.lot = UUID("12345678-1234-1234-1234-123456789abd");
            return true;
        }
    }

    auto expected = CompositeStockIdentity("0001", 0, UUID("12345678-1234-1234-1234-123456789abc"));
    string canonical;
    assert(tryFormatHttpKey(CompositeStockKey.fromValue(expected), canonical));
    assert(canonical == "v1~0001~0~12345678-1234-1234-1234-123456789abc");
    CompositeStockReadResolver resolver = delegate bool(HTTPServerRequest req, out CompositeStockReadContext context) {
        auto principal = req.headers.get("X-Test-Principal", "");
        auto mode = req.headers.get("X-Test-Mode", "");
        if (mode == "resolver-fail") throw new Exception("private resolver diagnostic");
        if (principal != "alice" && principal != "bob") return false;
        auto repo = new ScopedCompositeRepository(principal, mode, expected);
        if (mode != "null-service") context.service = new CompositeStockUseCases(repo);
        if (mode != "null-policy") context.authorize = (CompositeStockKey key) {
            if (mode == "policy-fail") throw new Exception("private policy diagnostic");
            assert(key.isAssigned);
            repo.permitted = key.value == expected;
            return repo.permitted;
        };
        return mode != "deny-resolve";
    };
    registerCompositeStockReadEndpoint(router, "/composite-endpoint-test/:id", resolver);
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

# Cross-check the documented status, media type, exact response projection,
# constants and security headers against the running generated endpoint.
assert_openapi_response() {
    python3 - "$1" "$2" "$3" "$work/response" "$work/headers" <<'PY'
import json, re, sys
from pathlib import Path
doc, route, status, body, raw_headers = sys.argv[1:]
document = json.loads(Path(doc).read_text())
operation = document["paths"][route]["get"]
def resolve(value, section):
    if "$ref" not in value:
        return value
    assert set(value) == {"$ref"}
    prefix = "#/components/" + section + "/"
    ref = value["$ref"]
    assert ref.startswith(prefix) and "/" not in ref[len(prefix):]
    return document["components"][section][ref[len(prefix):]]
response = resolve(operation["responses"][status], "responses")
media, content = next(iter(response["content"].items()))
headers = dict(line.lower().split(": ", 1) for line in Path(raw_headers).read_text().splitlines() if ": " in line)
assert headers["content-type"].split(";")[0] == media
for name, header in response["headers"].items():
    assert headers[name.lower()] == header["schema"]["const"]
schema = resolve(content["schema"], "schemas")
actual = json.loads(Path(body).read_text())
assert isinstance(actual, dict)
assert set(actual) == set(schema["required"]) == set(schema["properties"])
for name, rule in schema["properties"].items():
    value = actual[name]
    if "const" in rule:
        assert value == rule["const"], (name, value, rule)
    elif rule["type"] == "string":
        assert isinstance(value, str), (name, value)
        if "pattern" in rule:
            assert re.fullmatch(rule["pattern"], value)
        if "maxLength" in rule:
            assert len(value) <= rule["maxLength"]
PY
}

endpoint_result() {
    local principal="$1" mode="$2" key="$3" expected="$4" detail="$5"
    local status
    status=$(curl --path-as-is --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' \
        -H "X-Test-Principal: $principal" -H "X-Test-Mode: $mode" "$url/endpoint-test/$key")
    test "$status" = "$expected"
    if test "$expected" = 200; then
        python3 - "$work/response" "$work/headers" "$detail" <<'PY'
import json, sys
from pathlib import Path
assert json.loads(Path(sys.argv[1]).read_text()) == {"code":"000123","quantity":sys.argv[3]}
headers = Path(sys.argv[2]).read_text().lower().splitlines()
assert any(h.startswith("content-type: application/json") for h in headers)
assert "cache-control: no-store" in headers
assert "x-content-type-options: nosniff" in headers
PY
    else
        assert_problem "$expected" "$detail"
    fi
    assert_openapi_response "$stock_api" '/endpoint-test/{id}' "$expected"
    assert_openapi_response "$bundle_api" '/endpoint-test/{id}' "$expected"
}
# Same business key, distinct request-scoped test principals and repositories.
endpoint_result alice '' 000123 200 11
endpoint_result bob '' 000123 200 22
endpoint_result alice '' 000123 200 11
# No credential, invalid credential and resolver refusal all deny before lookup.
endpoint_result '' '' 000123 403 application.forbidden
endpoint_result outsider '' 000123 403 application.forbidden
endpoint_result alice deny-resolve 000123 403 application.forbidden
# Resolve before parsed-key validation; invalid keys never invoke the object policy.
endpoint_result '' '' a%20b 403 application.forbidden
endpoint_result alice policy-fail a%20b 400 request.invalid_fields
endpoint_result alice '' A 403 application.forbidden
endpoint_result alice missing 000123 404 application.not_found
endpoint_result alice resolver-fail 000123 500 internal.error
endpoint_result alice null-service 000123 500 internal.error
endpoint_result alice null-policy 000123 500 internal.error
endpoint_result alice policy-fail 000123 500 internal.error
endpoint_result alice repo-fail 000123 500 internal.error
endpoint_result alice wrong-key 000123 500 internal.error
# Read registration does not register mutation or collection endpoints.
for method in POST PUT PATCH DELETE; do
    status=$(curl --max-time 10 -sS -o "$work/response" -w '%{http_code}' -X "$method" \
        -H 'X-Test-Principal: alice' "$url/endpoint-test/000123")
    case "$status" in 404|405) ;; *) echo "Unexpected status $status for $method" >&2; exit 1 ;; esac
done
status=$(curl --max-time 10 -sS -o "$work/response" -w '%{http_code}' "$url/endpoint-test")
case "$status" in 404|405) ;; *) exit 1 ;; esac
curl --max-time 5 -fsS "$url/health" >/dev/null

composite_read_result() {
    local principal="$1" mode="$2" expected="$3" detail="$4"
    local status
    status=$(curl --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' \
        -H "X-Test-Principal: $principal" "$url/composite-read-test/$mode")
    test "$status" = "$expected"
    if test "$expected" = 200; then
        python3 - "$work/response" "$work/headers" "$detail" <<'PY'
import json, sys
from pathlib import Path
assert json.loads(Path(sys.argv[1]).read_text()) == {"plant":"0001","quantity":sys.argv[3]}
headers = Path(sys.argv[2]).read_text().lower().splitlines()
assert any(h.startswith("content-type: application/json") for h in headers)
assert "cache-control: no-store" in headers
assert "x-content-type-options: nosniff" in headers
PY
    else
        assert_problem "$expected" "$detail"
    fi
}
composite_read_result alice ok 200 9223372036854775807
composite_read_result bob ok 200 22
composite_read_result alice ok 200 9223372036854775807
composite_read_result outsider ok 403 application.forbidden
composite_read_result alice denied 403 application.forbidden
composite_read_result alice missing 404 application.not_found
composite_read_result alice unassigned 400 request.invalid_fields
composite_read_result alice unassigned-null 500 internal.error
for mode in policy-fail repo-fail null-policy null-service wrong-plant wrong-number wrong-lot; do
    composite_read_result alice "$mode" 500 internal.error
done
curl --max-time 5 -fsS "$url/health" >/dev/null

# Generated endpoint: validate decoded transport key only after trusted
# resolver success, then authorize the complete identity before lookup.
composite_endpoint_result() {
    local principal="$1" mode="$2" key="$3" expected="$4" detail="$5"
    local status
    status=$(curl --path-as-is --max-time 10 -sS -D "$work/headers" -o "$work/response" -w '%{http_code}' \
        -H "X-Test-Principal: $principal" -H "X-Test-Mode: $mode" "$url/composite-endpoint-test/$key")
    if test "$status" != "$expected"; then
        printf 'Composite endpoint expected %s got %s\n' "$expected" "$status" >&2
        cat "$work/response" >&2
        return 1
    fi
    if test "$expected" = 200; then
        python3 - "$work/response" "$work/headers" "$detail" <<'PY'
import json, sys
from pathlib import Path
assert json.loads(Path(sys.argv[1]).read_text()) == {"plant":"0001","quantity":sys.argv[3]}
headers = Path(sys.argv[2]).read_text().lower().splitlines()
assert any(h.startswith("content-type: application/json") for h in headers)
assert "cache-control: no-store" in headers
assert "x-content-type-options: nosniff" in headers
PY
    else
        assert_problem "$expected" "$detail"
    fi
    assert_openapi_response "$composite_api" '/composite-endpoint-test/{id}' "$expected"
    assert_openapi_response "$bundle_api" '/composite-endpoint-test/{id}' "$expected"
}
lot=12345678-1234-1234-1234-123456789abc
canonical="v1~0001~0~$lot"
composite_endpoint_result alice '' "$canonical" 200 11
composite_endpoint_result bob '' "$canonical" 200 22
composite_endpoint_result alice '' "$canonical" 200 11
# URLRouter's already-decoded segment is the contract, not raw URI spelling.
composite_endpoint_result alice '' "v1%7E0001%7E0%7E$lot" 200 11
composite_endpoint_result outsider '' "$canonical" 403 application.forbidden
composite_endpoint_result alice deny-resolve "$canonical" 403 application.forbidden
composite_endpoint_result outsider '' "v2~0001~0~$lot" 403 application.forbidden
for key in "v1~1~0~$lot" "v1~0001~1~$lot" "v1~0001~0~12345678-1234-1234-1234-123456789abd"; do
    composite_endpoint_result alice '' "$key" 403 application.forbidden
done
# A policy that throws if called proves invalid keys are rejected before it.
for key in "v2~0001~0~$lot" "0001~0~$lot" "v1~0001~0" "$canonical~extra" "v1~~0~$lot" \
    "v1~0001~01~$lot" "v1~0001~-0~$lot" "v1~0001~%2B1~$lot" "v1~0001~9223372036854775808~$lot" \
    "v1~0001~0~12345678-1234-1234-1234-123456789ABC" "v1~a%20b~0~$lot" \
    "v1~a%257Eb~0~$lot" "v1~$(printf '%065d' 0)~0~$lot"; do
    composite_endpoint_result alice policy-fail "$key" 400 request.invalid_fields
done
for key in "v1~a%2Fb~0~$lot" "v1~a%252Fb~0~$lot" "v1~a%5Cb~0~$lot"; do
    status=$(curl --path-as-is --max-time 10 -sS -o "$work/response" -w '%{http_code}' \
        -H 'X-Test-Principal: alice' -H 'X-Test-Mode: policy-fail' "$url/composite-endpoint-test/$key")
    case "$status" in 400|404) ;; *) echo "Unexpected status $status for encoded composite separator" >&2; exit 1 ;; esac
done
composite_endpoint_result alice missing "$canonical" 404 application.not_found
for mode in resolver-fail null-service null-policy policy-fail repo-fail wrong-plant wrong-number wrong-lot; do
    composite_endpoint_result alice "$mode" "$canonical" 500 internal.error
done
for method in POST PUT PATCH DELETE; do
    status=$(curl --max-time 10 -sS -o "$work/response" -w '%{http_code}' -X "$method" \
        -H 'X-Test-Principal: alice' "$url/composite-endpoint-test/$canonical")
    case "$status" in 404|405) ;; *) echo "Unexpected status $status for composite $method" >&2; exit 1 ;; esac
done
status=$(curl --max-time 10 -sS -o "$work/response" -w '%{http_code}' "$url/composite-endpoint-test")
case "$status" in 404|405) ;; *) exit 1 ;; esac
curl --max-time 5 -fsS "$url/health" >/dev/null
