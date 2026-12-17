#!/usr/bin/env bash
set -euo pipefail
cli="$(realpath "${1:?CLI path required}")"
compiler="${2:?Compiler required}"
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
for kind in repository usecase; do
    "$cli" generate "$kind" --model "$model" --project model-sample
done
"$cli" generate persistence --model "$model" --project model-sample --database memory
"$cli" generate schema --model "$model" --project model-sample --database sqlite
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
dub build --compiler="$compiler"
dub test --compiler="$compiler"
