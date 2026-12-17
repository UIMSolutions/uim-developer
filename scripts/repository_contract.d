module repository_contract;

// CI-only contract: every adapter starts with an empty isolated repository.
// The caller supplies two values with the same identity and different payloads.
void verifyRepository(Entity, Key, Repository)(Repository repo, Key key,
    Entity original, Entity updated) {
    assert(original != updated, "Contract requires distinct payloads");
    Entity found;
    assert(repo.list().length == 0);
    assert(!repo.find(key, found));
    assert(!repo.update(original));
    assert(!repo.remove(key));
    assert(repo.create(original));
    assert(!repo.create(updated));
    assert(repo.find(key, found) && found == original);
    assert(repo.list() == [original]);
    assert(repo.update(updated));
    assert(repo.find(key, found) && found == updated);
    assert(repo.list() == [updated]);
    assert(repo.remove(key));
    assert(!repo.remove(key));
    assert(!repo.find(key, found));
    assert(repo.list().length == 0);
}
