#!/usr/bin/env bash
# Exercise the exact same generated composite repository contract on both databases.
set -euo pipefail
cli="$(realpath "$1")"
compiler="$2"
database="$3"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
case "$database" in
    sqlite) key_number=uint ;;
    postgres)
        # Explicit opt-in; CI provisions a separate disposable database.
        # The generated libpq Connection sets options itself, so PGOPTIONS
        # cannot configure its search_path. Keep its default path unchanged.
        test "${UIM_TEST_POSTGRES_CORE:-}" = 1
        test "${PGDATABASE:-}" = uim_composite_test
        unset PGOPTIONS
        test "$(psql -Atqc 'SELECT current_database()')" = uim_composite_test
        test "$(psql -Atqc 'SELECT current_schema()')" = public
        test "$(psql -Atqc "SELECT to_regclass('public.entity_compositestock') IS NULL AND to_regclass('public.entity_compositekeyonly') IS NULL")" = t
        key_number=ulong
        ;;
    *) exit 2 ;;
esac
cd "$work"
"$cli" new neko-app composite-sample --database "$database"
cd composite-sample
printf '\ndependency "uim-foundation:core" version="0.3.0"\n' >> dub.sdl
cp dub.sdl "$work/original-manifest"
project=composite-sample
src=source/project_composite_sample
fields=(--field plant:string --field label:string --field number:long --field lot:UUID --field quantity:long)
"$cli" generate entity CompositeStock --project "$project" "${fields[@]}"
"$cli" generate metadata CompositeStock --project "$project" "${fields[@]}" --keys plant,number,lot
model=metadata/entity_compositestock.json
"$cli" generate repository --model "$model" --project "$project"
"$cli" generate usecase --model "$model" --project "$project"
"$cli" generate schema --model "$model" --project "$project" --database "$database" --unique label
schema="schema/${database}_entity_compositestock.sql"
target="$src/infrastructure/persistence/${database}_compositestock.d"
port="$src/domain/repositories/repository_compositestock.d"
grep -Fq 'PRIMARY KEY ("plant", "number", "lot")' "$schema"
cp "$schema" "$work/original-schema"
cp "$port" "$work/original-port"
reject_write() {
    local rc=0
    "$cli" generate persistence --model "$model" --project "$project" --database "$database" "$@" || rc=$?
    test "$rc" -ne 0
    test ! -e "$target"
}
# Missing/mismatched schema, identity contract, and noncanonical/symlink inputs.
reject_write
printf '\n-- changed schema\n' >> "$schema"
reject_write --unique label
cp "$work/original-schema" "$schema"
mv "$schema" "$work/moved-schema"
reject_write --unique label
ln -s "$work/moved-schema" "$schema"
reject_write --unique label
rm "$schema"
mv "$work/moved-schema" "$schema"
printf '\n// modified port\n' >> "$port"
reject_write --unique label
cp "$work/original-port" "$port"
"$cli" generate persistence --model "$model" --project "$project" --database "$database" --unique label
cp "$target" "$work/original-adapter"
rc=0
"$cli" generate persistence --model "$model" --project "$project" --database "$database" --unique label || rc=$?
test "$rc" -eq 1
cmp "$target" "$work/original-adapter"
cmp "$schema" "$work/original-schema"
cmp "$port" "$work/original-port"
cmp dub.sdl "$work/original-manifest"
# Key-only update must be existence preserving, including the numeric maximum.
"$cli" generate entity CompositeKeyOnly --project "$project" --field site:string --field number:"$key_number"
"$cli" generate metadata CompositeKeyOnly --project "$project" --field site:string --field number:"$key_number" --keys site,number
keymodel=metadata/entity_compositekeyonly.json
"$cli" generate repository --model "$keymodel" --project "$project"
"$cli" generate schema --model "$keymodel" --project "$project" --database "$database"
"$cli" generate persistence --model "$keymodel" --project "$project" --database "$database"
if test "$database" = sqlite; then
    cat > "$src/infrastructure/persistence/composite_backend.d" <<'DTEST'
module project_composite_sample.infrastructure.persistence.composite_backend;
import project_composite_sample.infrastructure.persistence.sqlitecore;
import project_composite_sample.infrastructure.persistence.sqlite_compositestock;
import project_composite_sample.infrastructure.persistence.sqlite_compositekeyonly;
import std.file : readText;
enum usingSQLite = true;
void initializeCompositeDatabase() {
    auto c = new Connection("composite.sqlite3");
    scope(exit) c.close();
    c.exec(readText("schema/sqlite_entity_compositestock.sql"));
    c.exec(readText("schema/sqlite_entity_compositekeyonly.sql"));
}
auto stockRepository() { return new SQLiteCompositeStockRepository("composite.sqlite3"); }
auto keyOnlyRepository() { return new SQLiteCompositeKeyOnlyRepository("composite.sqlite3"); }
DTEST
else
    psql -v ON_ERROR_STOP=1 -f "$schema"
    psql -v ON_ERROR_STOP=1 -f schema/postgres_entity_compositekeyonly.sql
    cat > "$src/infrastructure/persistence/composite_backend.d" <<'DTEST'
module project_composite_sample.infrastructure.persistence.composite_backend;
import project_composite_sample.infrastructure.persistence.postgres_compositestock;
import project_composite_sample.infrastructure.persistence.postgres_compositekeyonly;
enum usingSQLite = false;
void initializeCompositeDatabase() {}
auto stockRepository() { return new PostgresCompositeStockRepository; }
auto keyOnlyRepository() { return new PostgresCompositeKeyOnlyRepository; }
DTEST
fi
cat > "$src/infrastructure/persistence/composite_sql_test.d" <<'DTEST'
module project_composite_sample.infrastructure.persistence.composite_sql_test;
unittest {
    import project_composite_sample.infrastructure.persistence.composite_backend;
    import project_composite_sample.domain.entities.entity_compositestock;
    import project_composite_sample.domain.repositories.repository_compositestock;
    import project_composite_sample.domain.entities.entity_compositekeyonly;
    import project_composite_sample.domain.repositories.repository_compositekeyonly;
    import project_composite_sample.application.usecases.manage_compositestock;
    import std.uuid : UUID;
    import std.exception : assertThrown;
    initializeCompositeDatabase();
    auto repo = stockRepository();
    auto service = new CompositeStockUseCases(repo);
    auto first = UUID("12345678-1234-1234-1234-123456789abc");
    auto second = UUID("12345678-1234-1234-1234-123456789abd");
    auto a = CompositeStock("0001", "a", 0, first, 3);
    auto b = CompositeStock("1", "b", 0, first, 4);
    auto c = CompositeStock("0001", "c", long.min, first, 5);
    auto d = CompositeStock("0001", "d", 0, second, 6);
    auto e = CompositeStock("O'Brien; --", "e", long.max, first, 7);
    auto key = keyOfCompositeStock(a);
    CompositeStock found;
    static if (usingSQLite) {
        long low, high;
        double mean;
        assert(repo.count() == 0 && !repo.has(key) && !repo.has(CompositeStockKey.init));
        assert(!repo.summarize_quantity(low, high, mean));
    }
    assert(!service.find(CompositeStockKey.init, found));
    assert(!repo.remove(CompositeStockKey.init));
    assert(!repo.update(a) && !repo.remove(key));
    foreach (item; [a,b,c,d,e])
        assert(service.create(item) == CompositeStockChangeResult.success);
    assert(repo.list().length == 5);
    static if (usingSQLite) {
        assert(repo.count() == 5 && repo.has(keyOfCompositeStock(e)));
        assert(repo.summarize_quantity(low, high, mean));
        assert(low == 3 && high == 7 && mean == 5.0);
        assert(repo.summarize_number(low, high, mean));
        assert(low == long.min && high == long.max);
    }
    auto duplicateKey = a;
    duplicateKey.label = "different";
    assert(!repo.create(duplicateKey));
    auto duplicateUnique = a;
    duplicateUnique.number = 100;
    assertThrown(repo.create(duplicateUnique));
    auto reopened = stockRepository();
    foreach (item; [a,b,c,d,e])
        assert(reopened.find(keyOfCompositeStock(item), found) && found == item);
    a.quantity = 9;
    assert(service.update(a) == CompositeStockChangeResult.success);
    assert(reopened.find(key, found) && found == a);
    auto conflictUpdate = b;
    conflictUpdate.label = a.label;
    assertThrown(repo.update(conflictUpdate));
    assert(repo.find(keyOfCompositeStock(b), found) && found == b);
    foreach (item; [b,c,d,e])
        assert(reopened.find(keyOfCompositeStock(item), found) && found == item);
    assert(service.remove(key) == CompositeStockChangeResult.success);
    assert(!reopened.find(key, found));
    static if (usingSQLite) {
        assert(!reopened.has(key) && reopened.has(keyOfCompositeStock(b)));
        assert(reopened.count() == 4);
    }
    assert(!repo.remove(key) && !repo.update(a));
    foreach (item; [b,c,d,e]) {
        assert(reopened.find(keyOfCompositeStock(item), found) && found == item);
        assert(repo.remove(keyOfCompositeStock(item)));
    }
    assert(repo.list().length == 0);

    auto only = keyOnlyRepository();
    auto maxNumber = typeof(CompositeKeyOnly.init.number).max;
    auto x = CompositeKeyOnly("0001", maxNumber);
    auto y = CompositeKeyOnly("1", maxNumber);
    auto z = CompositeKeyOnly("0001", 0);
    CompositeKeyOnly got;
    assert(!only.update(x));
    foreach (item; [x,y,z]) assert(only.create(item));
    assert(!only.create(x));
    assert(only.update(x));
    assert(only.find(keyOfCompositeKeyOnly(x), got) && got == x);
    assert(only.remove(keyOfCompositeKeyOnly(x)) && !only.update(x));
    foreach (item; [y,z]) {
        assert(only.find(keyOfCompositeKeyOnly(item), got) && got == item);
        assert(only.remove(keyOfCompositeKeyOnly(item)));
    }
    assert(only.list().length == 0);
}
DTEST
dub build --compiler="$compiler"
dub test --compiler="$compiler"
