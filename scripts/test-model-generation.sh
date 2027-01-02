#!/usr/bin/env bash
set -euo pipefail
cli="$(realpath "${1:?CLI path required}")"
compiler="${2:?Compiler required}"
bash "$(dirname "$0")/test-model-edit.sh" "$cli"
contract="$(realpath "$(dirname "$0")/repository_contract.d")"
request_tests="$(realpath "$(dirname "$0")/test-json-requests.sh")"
legacy_codec="$(realpath "$(dirname "$0")/fixtures/json_legacy.d")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
"$cli" generate json Legacy --project model-sample --field code:string --field quantity:long --dry-run > "$work/preview.txt"
grep -Fq 'jsoncore.d (create or reuse; no project inspected)' "$work/preview.txt"
test ! -e source
"$cli" new neko-app model-sample --database sqlite
cd model-sample
"$cli" generate entity Warehouse --project model-sample --field code:string --field quantity:long
"$cli" generate metadata Warehouse --project model-sample --field code:string --field quantity:long --key code --dry-run
test ! -e metadata
"$cli" generate metadata Warehouse --project model-sample --field code:string --field quantity:long --key code
model=metadata/entity_warehouse.json
entity=source/project_model_sample/domain/entities/entity_warehouse.d
cp "$entity" "$work/original.d"
rm "$entity"
"$cli" generate entity --model "$model" --project model-sample
cmp "$entity" "$work/original.d"
printf '\n// modified entity\n' >> "$entity"
rc=0
"$cli" generate repository --model "$model" --project model-sample || rc=$?
test "$rc" -ne 0
test ! -e source/project_model_sample/domain/repositories/repository_warehouse.d
cp "$work/original.d" "$entity"
for kind in repository usecase; do
    "$cli" generate "$kind" --model "$model" --project model-sample
done
port=source/project_model_sample/domain/repositories/repository_warehouse.d
cp "$port" "$work/original-port.d"
printf '\n// modified repository\n' >> "$port"
rc=0
"$cli" generate persistence --model "$model" --project model-sample --database memory || rc=$?
test "$rc" -ne 0
test ! -e source/project_model_sample/infrastructure/persistence/memory_warehouse.d
cp "$work/original-port.d" "$port"
"$cli" generate persistence --model "$model" --project model-sample --database memory
"$cli" generate schema --model "$model" --project model-sample --database sqlite
"$cli" generate persistence --model "$model" --project model-sample --database sqlite
"$cli" generate schema --model "$model" --project model-sample --database postgres
python3 - <<'PY'
import json, sqlite3
with open("metadata/entity_warehouse.json") as f:
    model = json.load(f)
assert model["entities"][0]["identityFields"] == ["code"]
db = sqlite3.connect(":memory:")
with open("schema/sqlite_entity_warehouse.sql") as f:
    db.executescript(f.read())
db.execute("INSERT INTO entity_warehouse VALUES (?,?)", ("A", 3))
assert db.execute("SELECT quantity FROM entity_warehouse WHERE code = ?", ("A",)).fetchone() == (3,)
try:
    db.execute("INSERT INTO entity_warehouse VALUES (?,?)", ("A", 4))
except sqlite3.IntegrityError:
    pass
else:
    raise AssertionError("Primary key constraint missing")
PY
rc=0
"$cli" generate repository --model "$model" --project model-sample --key id --dry-run || rc=$?
test "$rc" -eq 2
rc=0
"$cli" generate entity --model "$model" --project model-sample || rc=$?
test "$rc" -eq 1
cmp "$entity" "$work/original.d"
cp "$contract" source/repository_contract.d
cat > source/project_model_sample/infrastructure/persistence/model_sqlite_test.d <<'DTEST'
module project_model_sample.infrastructure.persistence.model_sqlite_test;
unittest {
    import project_model_sample.infrastructure.persistence.sqlitecore;
    import project_model_sample.infrastructure.persistence.sqlite_warehouse;
    import project_model_sample.infrastructure.persistence.memory_warehouse;
    import repository_contract : verifyRepository;
    import project_model_sample.domain.entities.entity_warehouse;
    import std.file : tempDir, mkdir, rmdirRecurse, readText;
    import std.path : buildPath;
    import std.uuid : randomUUID;
    auto dir = buildPath(tempDir(), "uim-model-sqlite-" ~ randomUUID().toString());
    mkdir(dir);
    scope(exit) rmdirRecurse(dir);
    auto path = buildPath(dir, "test.sqlite3");
    auto c = new Connection(path);
    c.exec(readText("schema/sqlite_entity_warehouse.sql"));
    c.close();
    auto repo = new SQLiteWarehouseRepository(path);
    verifyRepository(new MemoryWarehouseRepository, "A", Warehouse("A", 3), Warehouse("A", 4));
    verifyRepository(repo, "A", Warehouse("A", 3), Warehouse("A", 4));
    Warehouse item = Warehouse("A", 3);
    Warehouse found;
    assert(repo.create(item));
    assert(!repo.create(item));
    auto reopened = new SQLiteWarehouseRepository(path);
    assert(reopened.find("A", found) && found == item);
    item.quantity = 4;
    assert(reopened.update(item));
    assert(repo.list() == [item]);
    assert(repo.remove("A"));
    assert(!repo.remove("A"));
}
DTEST
"$cli" generate entity Payload --project model-sample --field code:string --field amount:ulong --field balance:long --field enabled:bool --field ratio:double --field count:uint --field signedCount:int --field precision:float --field uid:UUID --field day:Date
"$cli" generate metadata Payload --project model-sample --field code:string --field amount:ulong --field balance:long --field enabled:bool --field ratio:double --field count:uint --field signedCount:int --field precision:float --field uid:UUID --field day:Date --key code
payload_entity=source/project_model_sample/domain/entities/entity_payload.d
cp "$payload_entity" "$work/original-payload.d"
# The generator intentionally refuses to overwrite an existing entity.
rc=0
"$cli" generate entity --model metadata/entity_payload.json --project model-sample || rc=$?
test "$rc" -eq 1
cmp "$payload_entity" "$work/original-payload.d"
rm "$payload_entity"
"$cli" generate entity --model metadata/entity_payload.json --project model-sample
cmp "$payload_entity" "$work/original-payload.d"
http=source/project_model_sample/presentation/http
core="$http/jsoncore.d"
payload="$http/json_payload.d"
warehouse="$http/json_warehouse.d"
payload_model=metadata/entity_payload.json
reject_json() {
    local rc=0
    "$cli" generate json "$@" || rc=$?
    test "$rc" -eq 1
}
"$cli" generate json --model "$payload_model" --project model-sample --dry-run > "$work/preview.txt"
grep -Fxq "$core (create)" "$work/preview.txt"
test ! -e "$core"
test ! -e "$payload"

# An existing codec (including a dangling symlink) must not create the runtime.
printf 'existing codec\n' > "$payload"
cp "$payload" "$work/sentinel.d"
reject_json --model "$payload_model" --project model-sample
cmp "$payload" "$work/sentinel.d"
test ! -e "$core"
rm "$payload"
ln -s "$work/missing-codec.d" "$payload"
reject_json --model "$payload_model" --project model-sample
test -L "$payload"
test ! -e "$work/missing-codec.d"
test ! -e "$core"
rm "$payload"
ln -s "$work/sentinel.d" "$payload"
reject_json --model "$payload_model" --project model-sample
test -L "$payload"
grep -Fxq 'existing codec' "$work/sentinel.d"
test ! -e "$core"
rm "$payload"

# Reject noncanonical, dangling and live runtime entries before codec creation.
printf 'custom runtime\n' > "$core"
cp "$core" "$work/custom-core.d"
reject_json --model "$payload_model" --project model-sample --dry-run
reject_json --model "$payload_model" --project model-sample
cmp "$core" "$work/custom-core.d"
test ! -e "$payload"
rm "$core"
ln -s "$work/missing-core.d" "$core"
reject_json --model "$payload_model" --project model-sample
test -L "$core"
test ! -e "$work/missing-core.d"
test ! -e "$payload"
rm "$core"
ln -s "$work/custom-core.d" "$core"
reject_json --model "$payload_model" --project model-sample
test -L "$core"
grep -Fxq 'custom runtime' "$work/custom-core.d"
test ! -e "$payload"
rm "$core"
mkdir "$core"
reject_json --model "$payload_model" --project model-sample
test -d "$core"
test ! -e "$payload"
rmdir "$core"

# Refuse symlink parent directories, even if the source is canonical.
entities=source/project_model_sample/domain/entities
mv "$entities" "$work/entities"
ln -s "$work/entities" "$entities"
reject_json --model "$payload_model" --project model-sample
test ! -e "$core"
test ! -e "$payload"
cmp "$work/entities/entity_payload.d" "$work/original-payload.d"
rm "$entities"
mv "$work/entities" "$entities"
mv "$http" "$work/http"
ln -s "$work/http" "$http"
reject_json --model "$payload_model" --project model-sample
test ! -e "$work/http/jsoncore.d"
test ! -e "$work/http/json_payload.d"
rm "$http"
mv "$work/http" "$http"
# Reject a symlink entity even when its target is the exact canonical source.
rm "$payload_entity"
ln -s "$work/original-payload.d" "$payload_entity"
reject_json --model "$payload_model" --project model-sample
test ! -e "$core"
test ! -e "$payload"
rm "$payload_entity"
cp "$work/original-payload.d" "$payload_entity"
printf '\n// changed entity\n' >> "$payload_entity"
reject_json --model "$payload_model" --project model-sample
test ! -e "$core"
test ! -e "$payload"
cp "$work/original-payload.d" "$payload_entity"

"$cli" generate json --model "$payload_model" --project model-sample
test -f "$core"
cp "$core" "$work/original-jsoncore.d"
cp "$payload" "$work/original-jsonpayload.d"
reject_json --model "$payload_model" --project model-sample
cmp "$core" "$work/original-jsoncore.d"
cmp "$payload" "$work/original-jsonpayload.d"
# A byte-identical runtime reached through a symlink must also be rejected.
rm "$core"
ln -s "$work/original-jsoncore.d" "$core"
reject_json --model "$model" --project model-sample
test -L "$core"
test ! -e "$warehouse"
rm "$core"
cp "$work/original-jsoncore.d" "$core"
"$cli" generate json --model "$model" --project model-sample --dry-run > "$work/preview.txt"
grep -Fxq "$core (reuse)" "$work/preview.txt"
test ! -e "$warehouse"
cmp "$core" "$work/original-jsoncore.d"
"$cli" generate json --model "$model" --project model-sample
cmp "$core" "$work/original-jsoncore.d"
test -f "$warehouse"
test "$(find "$http" -name jsoncore.d | wc -l)" -eq 1
for codec in "$payload" "$warehouse"; do
    grep -Fq 'import project_model_sample.presentation.http.jsoncore : encodeField, decodeField;' "$codec"
    if grep -Eq '^(private )?(JSONValue encodeField|T decodeField)' "$codec"; then
        echo "Unexpected duplicated field helpers in $codec" >&2
        exit 1
    fi
done
# Compile the unchanged 0.3.6a implementation alongside the new codecs.
"$cli" generate entity Legacy --project model-sample --field code:string --field quantity:long
cp "$legacy_codec" "$http/json_legacy.d"
cat > source/project_model_sample/presentation/http/json_payload_test.d <<'DTEST'
module project_model_sample.presentation.http.json_payload_test;
unittest {
    import project_model_sample.domain.entities.entity_payload;
    import project_model_sample.presentation.http.json_payload;
    import project_model_sample.presentation.http.json_warehouse;
    import project_model_sample.presentation.http.json_legacy;
    import project_model_sample.domain.entities.entity_warehouse;
    import project_model_sample.domain.entities.entity_legacy;
    import std.json : parseJSON, JSONValue;
    import std.uuid : randomUUID;
    import std.datetime : Date;
    import std.exception : assertThrown;
    auto item = Payload("O'Brien — ä", ulong.max, long.min, true, 0.1, uint.max, int.min, 0.125f, randomUUID(), Date(2024,2,29));
    auto wire = encodePayload(item);
    assert(wire["amount"].str == "18446744073709551615");
    assert(wire["balance"].str == "-9223372036854775808");
    assert(decodePayload(parseJSON(wire.toString())) == item);
    wire["amount"] = JSONValue("18446744073709551616");
    assertThrown(decodePayload(wire));
    wire = encodePayload(item);
    wire["enabled"] = JSONValue(1);
    assertThrown(decodePayload(wire));
    wire = encodePayload(item);
    wire["extra"] = JSONValue("unexpected");
    assertThrown(decodePayload(wire));
    wire = encodePayload(item);
    wire["balance"] = JSONValue("-0");
    assertThrown(decodePayload(wire));
    wire = encodePayload(item);
    wire["count"] = JSONValue(-1);
    assertThrown(decodePayload(wire));
    wire = encodePayload(item);
    wire["day"] = JSONValue("2023-02-29");
    assertThrown(decodePayload(wire));
    wire = encodePayload(item);
    wire["uid"] = JSONValue("not-a-uuid");
    assertThrown(decodePayload(wire));
    auto stock = Warehouse("A", long.max);
    auto stockWire = encodeWarehouse(stock);
    assert(stockWire["quantity"].str == "9223372036854775807");
    assert(decodeWarehouse(parseJSON(stockWire.toString())) == stock);
    stockWire["quantity"] = JSONValue(1);
    assertThrown(decodeWarehouse(stockWire));
    auto legacy = Legacy("old", long.min);
    assert(decodeLegacy(parseJSON(encodeLegacy(legacy).toString())) == legacy);
}
DTEST
# Composite identity uses actual Foundation 0.3.0 TypedIdentifier in an opt-in project.
"$cli" generate entity StockPosition --project model-sample --field plant:string --field number:long --field lot:UUID --field quantity:long
fields=(--field plant:string --field number:long --field lot:UUID --field quantity:long)
reject_composite() {
    local rc=0
    "$cli" generate "$@" || rc=$?
    test "$rc" -eq 2
}
for keys in plant plant,plant plant, number,plant plant,missing plant,lot,number; do
    reject_composite metadata StockPosition --project model-sample "${fields[@]}" --keys "$keys" --dry-run
done
reject_composite metadata StockPosition --project model-sample "${fields[@]}" --key plant --keys plant,number --dry-run
"$cli" generate metadata StockPosition --project model-sample "${fields[@]}" --keys plant,number,lot
composite=metadata/entity_stockposition.json
python3 - <<'PY'
import json
with open("metadata/entity_stockposition.json") as f:
    entity = json.load(f)["entities"][0]
assert entity["identityFields"] == ["plant", "number", "lot"]
assert [field["name"] for field in entity["fields"] if field["identity"]] == entity["identityFields"]
PY
composite_entity=source/project_model_sample/domain/entities/entity_stockposition.d
cp "$composite_entity" "$work/composite-entity"
rm "$composite_entity"
"$cli" generate entity --model "$composite" --project model-sample
cmp "$composite_entity" "$work/composite-entity"
"$cli" generate json --model "$composite" --project model-sample
cmp "$core" "$work/original-jsoncore.d"
composite_port=source/project_model_sample/domain/repositories/repository_stockposition.d
composite_memory=source/project_model_sample/infrastructure/persistence/memory_stockposition.d
"$cli" generate repository --model "$composite" --project model-sample --dry-run > "$work/composite-preview"
grep -Fq 'TypedIdentifier!("project_model_sample.StockPosition", StockPositionIdentity)' "$work/composite-preview"
cp dub.sdl "$work/composite-manifest-before"
rc=0
"$cli" generate repository --model "$composite" --project model-sample || rc=$?
test "$rc" -eq 1
test ! -e "$composite_port"
cmp dub.sdl "$work/composite-manifest-before"
printf '\ndependency "uim-foundation:core" version="0.3.0"\n' >> dub.sdl
cp dub.sdl "$work/composite-manifest-opt-in"
reject_composite repository --model "$composite" --project model-sample --key plant --dry-run
reject_composite repository StockPosition --project model-sample --keys plant,number --key plant --dry-run
"$cli" generate repository --model "$composite" --project model-sample
"$cli" generate usecase --model "$composite" --project model-sample
cp "$composite_port" "$work/composite-port"
printf '\n// changed port\n' >> "$composite_port"
rc=0
"$cli" generate persistence --model "$composite" --project model-sample --database memory || rc=$?
test "$rc" -ne 0
test ! -e "$composite_memory"
cp "$work/composite-port" "$composite_port"
"$cli" generate persistence --model "$composite" --project model-sample --database memory
cmp dub.sdl "$work/composite-manifest-opt-in"
# SQL now accepts the full ordered model key, never a scalar fallback.
for database in sqlite postgres; do
    for kind in schema persistence; do
        "$cli" generate "$kind" --model "$composite" --project model-sample --database "$database" --dry-run > "$work/composite-model-preview"
        "$cli" generate "$kind" StockPosition --project model-sample --database "$database" --keys plant,number,lot "${fields[@]}" --dry-run > "$work/composite-manual-preview"
        cmp "$work/composite-model-preview" "$work/composite-manual-preview"
        reject_composite "$kind" --model "$composite" --project model-sample --database "$database" --key plant --dry-run
        reject_composite "$kind" StockPosition --project model-sample --database "$database" --keys plant,lot,number "${fields[@]}" --dry-run
        reject_composite "$kind" StockPosition --project model-sample --database "$database" --key plant --keys plant,number,lot "${fields[@]}" --dry-run
    done
    test ! -e "schema/${database}_entity_stockposition.sql"
    test ! -e "source/project_model_sample/infrastructure/persistence/${database}_stockposition.d"
done
# Composite read previews are supported; this project is not opted in to HTTP request runtime.
"$cli" generate read --model "$composite" --project model-sample --expose plant --dry-run > "$work/composite-read-preview"
grep -Fq 'keyOfStockPosition(item) == key' "$work/composite-read-preview"
rc=0
"$cli" generate read --model "$composite" --project model-sample --expose plant || rc=$?
test "$rc" -eq 1
"$cli" generate read-endpoint --model "$composite" --project model-sample --expose plant --dry-run > "$work/composite-endpoint-preview"
grep -Fq 'registerStockPositionReadEndpoint' "$work/composite-endpoint-preview"
rc=0
"$cli" generate read-endpoint --model "$composite" --project model-sample --expose plant || rc=$?
test "$rc" -eq 1
reject_composite read-endpoint --model "$composite" --project model-sample --expose plant --key plant --dry-run
test ! -e source/project_model_sample/presentation/http/read_stockposition.d
test ! -e source/project_model_sample/presentation/http/readendpoint_stockposition.d
cmp "$composite_port" "$work/composite-port"
# Bundle preview is pure JSON, but publishing still needs an opted-in
# canonical read endpoint and runtime in the target application.
"$cli" generate openapi-bundle --project model-sample --endpoint "$composite" --route /api/stock/:id --expose plant --dry-run > "$work/composite-bundle-preview"
python3 - "$work/composite-bundle-preview" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
assert set(doc["paths"]) == {"/api/stock/{id}"}
assert doc["paths"]["/api/stock/{id}"]["get"]["x-uim-requires-trusted-resolver"]
PY
rc=0
"$cli" generate openapi-bundle --project model-sample --endpoint "$composite" --route /api/stock/:id --expose plant || rc=$?
test "$rc" -eq 1
test ! -e docs/openapi.json

cat > source/project_model_sample/infrastructure/persistence/composite_identity_test.d <<'DTEST'
module project_model_sample.infrastructure.persistence.composite_identity_test;
unittest {
    import project_model_sample.domain.entities.entity_stockposition;
    import project_model_sample.domain.repositories.repository_stockposition;
    import project_model_sample.infrastructure.persistence.memory_stockposition;
    import project_model_sample.application.usecases.manage_stockposition;
    import uim.foundation.core.datatypes.identifiers.helper : isCompositeKey;
    import std.uuid : UUID;
    static assert(isCompositeKey!StockPositionIdentity);
    auto firstLot = UUID("12345678-1234-1234-1234-123456789abc");
    auto secondLot = UUID("12345678-1234-1234-1234-123456789abd");
    auto a = StockPosition("0001", 0, firstLot, 3);
    auto b = StockPosition("1", 0, firstLot, 4);
    auto c = StockPosition("0001", 1, firstLot, 5);
    auto d = StockPosition("0001", 0, secondLot, 6);
    auto key = keyOfStockPosition(a);
    assert(key.isAssigned && key.value.plant == "0001" && key.value.number == 0 && key.value.lot == firstLot);
    assert(key != StockPositionKey.init);
    auto repo = new MemoryStockPositionRepository;
    auto independent = new MemoryStockPositionRepository;
    auto service = new StockPositionUseCases(repo);
    foreach (item; [a,b,c,d])
        assert(service.create(item) == StockPositionChangeResult.success);
    assert(service.create(a) == StockPositionChangeResult.conflict);
    assert(service.list().length == 4 && independent.list().length == 0);
    StockPosition found;
    foreach (item; [a,b,c,d])
        assert(service.find(keyOfStockPosition(item), found) && found == item);
    assert(!service.find(StockPositionKey.init, found));
    a.quantity = 9;
    assert(service.update(a) == StockPositionChangeResult.success);
    assert(service.find(key, found) && found == a);
    assert(service.remove(key) == StockPositionChangeResult.success);
    assert(!service.find(key, found));
    foreach (item; [b,c,d])
        assert(service.find(keyOfStockPosition(item), found) && found == item);
}
DTEST

dub build --compiler="$compiler"
dub test --compiler="$compiler"

# Separate opt-in HTTP request validation integration on the same compiler.
bash "$request_tests" "$cli" "$compiler"
