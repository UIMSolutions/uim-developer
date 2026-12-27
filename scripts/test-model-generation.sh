#!/usr/bin/env bash
set -euo pipefail
cli="$(realpath "${1:?CLI path required}")"
compiler="${2:?Compiler required}"
contract="$(realpath "$(dirname "$0")/repository_contract.d")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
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
"$cli" generate json --model metadata/entity_payload.json --project model-sample --dry-run
test ! -e source/project_model_sample/presentation/http/json_payload.d
"$cli" generate json --model metadata/entity_payload.json --project model-sample
core=source/project_model_sample/presentation/http/jsoncore.d
test -f "$core"
cp "$core" "$work/original-jsoncore.d"
"$cli" generate json --model "$model" --project model-sample
cmp "$core" "$work/original-jsoncore.d"
test -f source/project_model_sample/presentation/http/json_warehouse.d
cat > source/project_model_sample/presentation/http/json_payload_test.d <<'DTEST'
module project_model_sample.presentation.http.json_payload_test;
unittest {
    import project_model_sample.domain.entities.entity_payload;
    import project_model_sample.presentation.http.json_payload;
    import std.json : parseJSON, JSONValue;
    import std.uuid : randomUUID;
    import std.datetime : Date;
    import std.exception : assertThrown;
    auto item = Payload("O'Brien — ä", ulong.max, long.min, true, 0.1, uint.max, int.min, 0.125f, randomUUID(), Date(2024,2,29));
    auto wire = encodePayload(item);
    assert(wire["amount"].str == "18446744073709551615");
    assert(decodePayload(parseJSON(wire.toString())) == item);
    wire["amount"] = JSONValue("18446744073709551616");
    assertThrown(decodePayload(wire));
    wire = encodePayload(item);
    wire["enabled"] = JSONValue(1);
    assertThrown(decodePayload(wire));
    wire = encodePayload(item);
    wire["extra"] = JSONValue("unexpected");
    assertThrown(decodePayload(wire));
}
DTEST
dub build --compiler="$compiler"
dub test --compiler="$compiler"
