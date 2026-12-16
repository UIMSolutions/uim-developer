module uim.developer.codegen.usecase;
import uim.developer.modeling.entity : validIdentifier;
import uim.developer.scaffolding.plan : PlannedFile, validProjectName;
import std.array : replace;
import std.ascii : toLower;
import std.exception : enforce;

PlannedFile renderUseCase(string project, string entity) {
    enforce(validProjectName(project), "Invalid project name");
    enforce(validIdentifier(entity) && entity[0] >= 'A' && entity[0] <= 'Z',
        "Invalid entity name");
    auto ns = "project_" ~ project.replace("-", "_");
    string leaf;
    foreach (c; entity) leaf ~= toLower(c);
    auto code = (q"END
module @NS@.application.usecases.manage_@LEAF@;

import @NS@.domain.entities.entity_@LEAF@ : @ENTITY@;
import @NS@.domain.repositories.repository_@LEAF@ : @ENTITY@Repository, @ENTITY@Key;
import std.exception : enforce;

/// Business-rule hook. Return false to reject a create or update.
/// The default rule accepts all values; implement real business rules here.
alias @ENTITY@Validator = bool function(const ref @ENTITY@);
enum @ENTITY@ChangeResult { success, invalid, conflict, missing }

private bool acceptAll(const ref @ENTITY@ item) { return true; }

/// Application orchestration depends only on the domain port.
/// Repository exceptions are propagated, not disguised as business outcomes.
final class @ENTITY@UseCases {
    private @ENTITY@Repository repository;
    private @ENTITY@Validator validator;

    this(@ENTITY@Repository repository, @ENTITY@Validator validator = null) {
        enforce(repository !is null, "Repository required");
        this.repository = repository;
        this.validator = validator is null ? &acceptAll : validator;
    }

    @ENTITY@[] list() { return repository.list(); }

    bool find(@ENTITY@Key key, out @ENTITY@ item) {
        return repository.find(key, item);
    }

    @ENTITY@ChangeResult create(@ENTITY@ item) {
        if (!validator(item)) return @ENTITY@ChangeResult.invalid;
        return repository.create(item) ? @ENTITY@ChangeResult.success : @ENTITY@ChangeResult.conflict;
    }

    @ENTITY@ChangeResult update(@ENTITY@ item) {
        if (!validator(item)) return @ENTITY@ChangeResult.invalid;
        return repository.update(item) ? @ENTITY@ChangeResult.success : @ENTITY@ChangeResult.missing;
    }

    @ENTITY@ChangeResult remove(@ENTITY@Key key) {
        return repository.remove(key) ? @ENTITY@ChangeResult.success : @ENTITY@ChangeResult.missing;
    }
}

unittest {
    import std.exception : assertThrown;
    // Test double verifies orchestration without SQL or HTTP. This is not a
    // persistence implementation and does not infer a key from the entity.
    final class FakeRepository : @ENTITY@Repository {
        bool present;
        bool fail;
        @ENTITY@ stored;
        uint mutations;
        @ENTITY@[] list() { return present ? [stored] : []; }
        bool find(@ENTITY@Key key, out @ENTITY@ item) {
            if (!present) return false;
            item = stored;
            return true;
        }
        bool create(@ENTITY@ item) {
            ++mutations;
            if (fail) throw new Exception("Test infrastructure failure");
            if (present) return false;
            stored = item;
            present = true;
            return true;
        }
        bool update(@ENTITY@ item) {
            ++mutations;
            if (!present) return false;
            stored = item;
            return true;
        }
        bool remove(@ENTITY@Key key) {
            ++mutations;
            if (!present) return false;
            present = false;
            return true;
        }
    }
    static bool reject(const ref @ENTITY@ item) { return false; }
    auto repo = new FakeRepository;
    auto service = new @ENTITY@UseCases(repo);
    auto rejecting = new @ENTITY@UseCases(repo, &reject);
    @ENTITY@ item;
    @ENTITY@Key key;
    assertThrown(new @ENTITY@UseCases(null));
    assert(service.list().length == 0);
    assert(!service.find(key, item));
    assert(service.update(item) == @ENTITY@ChangeResult.missing);
    assert(service.remove(key) == @ENTITY@ChangeResult.missing);
    auto before = repo.mutations;
    assert(rejecting.create(item) == @ENTITY@ChangeResult.invalid);
    assert(rejecting.update(item) == @ENTITY@ChangeResult.invalid);
    assert(repo.mutations == before);
    assert(service.create(item) == @ENTITY@ChangeResult.success);
    assert(service.create(item) == @ENTITY@ChangeResult.conflict);
    assert(service.list().length == 1 && service.find(key, item));
    assert(service.update(item) == @ENTITY@ChangeResult.success);
    assert(service.remove(key) == @ENTITY@ChangeResult.success);
    assert(!service.find(key, item));
    repo.fail = true;
    assertThrown(service.create(item));
}
END").replace("@NS@", ns).replace("@LEAF@", leaf).replace("@ENTITY@", entity);
    return PlannedFile("source/" ~ ns ~ "/application/usecases/manage_" ~ leaf ~ ".d", code);
}

unittest {
    import std.algorithm : canFind;
    import std.exception : assertThrown;
    auto file = renderUseCase("sample", "Material");
    assert(file.path == "source/project_sample/application/usecases/manage_material.d");
    assert(file.content.canFind("MaterialRepository repository"));
    assert(file.content.canFind("MaterialChangeResult.invalid"));
    assert(!file.content.canFind("import vibe"));
    assertThrown(renderUseCase("../bad", "Material"));
}
