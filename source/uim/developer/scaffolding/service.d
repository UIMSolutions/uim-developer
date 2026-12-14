module uim.developer.scaffolding.service;
import uim.developer.scaffolding.plan : ProjectPlan, PlannedFile;
import std.array : replace;

/// Internal template; caller validates project name before rendering.
package ProjectPlan servicePlan(string name) {
    auto ns = "project_" ~ name.replace("-", "_");
    auto root = "source/" ~ ns ~ "/";
    ProjectPlan plan;
    plan.name = name;
    void add(string path, string content) {
        plan.files ~= PlannedFile(path, content.replace("@MODULE@", ns).replace("@PROJECT@", name));
    }
    add("dub.sdl", `name "@PROJECT@"
description "Generated clean-hexagonal vibe.d service"
targetType "executable"
targetName "service"
targetPath "build"
sourcePaths "source"
importPaths "source"
dependency "vibe-d" version="~>0.10.7"
`);
    add(".gitignore", ".dub/\nbuild/\n*-test-*\n*.o\n*.a\n");
    add(".dockerignore", ".git\n.dub\nbuild\n*-test-*\n");
    add(root ~ "domain/entities/item.d", `module @MODULE@.domain.entities.item;

struct Item {
    string id;
    string name;
}
`);
    add(root ~ "domain/repositories/items.d", `module @MODULE@.domain.repositories.items;
import @MODULE@.domain.entities.item : Item;

/// Read-only example port; not a persistent store.
interface ItemRepository {
    Item[] list();
}
`);
    add(root ~ "application/usecases/listitems.d", `module @MODULE@.application.usecases.listitems;
import @MODULE@.domain.entities.item : Item;
import @MODULE@.domain.repositories.items : ItemRepository;

Item[] listItems(ItemRepository repository) {
    return repository.list();
}
`);
    add(root ~ "infrastructure/persistence/memory.d", `module @MODULE@.infrastructure.persistence.memory;
import @MODULE@.domain.entities.item : Item;
import @MODULE@.domain.repositories.items : ItemRepository;

final class MemoryItems : ItemRepository {
    Item[] list() {
        // Fresh result on each call; no shared mutable storage.
        return [Item("demo", "Example item")];
    }
}
unittest {
    import @MODULE@.application.usecases.listitems : listItems;
    auto repository = new MemoryItems;
    auto result = listItems(repository);
    assert(result.length == 1 && result[0].id == "demo");
    result[0].name = "changed";
    assert(repository.list()[0].name == "Example item");
}
`);
    add(root ~ "infrastructure/configuration/settings.d", `module @MODULE@.infrastructure.configuration.settings;
import std.conv : to;
import std.exception : enforce;
import std.process : environment;

struct Settings {
    string host = "127.0.0.1";
    ushort port = 8080;
}

Settings loadSettings() {
    auto result = Settings.init;
    result.host = environment.get("UIM_HOST", result.host);
    result.port = to!ushort(environment.get("UIM_PORT", "8080"));
    enforce(result.host.length != 0 && result.port > 0, "Invalid listen address");
    return result;
}
`);
    add(root ~ "presentation/http/routes.d", `module @MODULE@.presentation.http.routes;
import vibe.d;
import @MODULE@.application.usecases.listitems : listItems;
import @MODULE@.infrastructure.persistence.memory : MemoryItems;

private void health(HTTPServerRequest req, HTTPServerResponse res) {
    res.writeBody("{\\"status\\":\\"ok\\"}", "application/json");
}

private void ready(HTTPServerRequest req, HTTPServerResponse res) {
    // Read-only demonstration has no external readiness dependencies.
    res.writeBody("{\\"status\\":\\"ready\\"}", "application/json");
}

private void items(HTTPServerRequest req, HTTPServerResponse res) {
    // Per-request adapter: avoids sharing thread-local mutable objects.
    auto data = listItems(new MemoryItems);
    res.writeBody(serializeToJson(data).toString(), "application/json");
}

URLRouter createRouter() {
    auto router = new URLRouter;
    router.get("/health", &health);
    router.get("/ready", &ready);
    router.get("/api/v1/items", &items);
    return router;
}
`);
    // Template literal above uses JS escaping; normalize the generated D JSON literals.
    plan.files[$-1].content = plan.files[$-1].content.replace("\\\\\"", "\\\"");
    add("source/app.d", `module app;
import vibe.d;
import @MODULE@.infrastructure.configuration.settings : loadSettings;
import @MODULE@.presentation.http.routes : createRouter;

void main() {
    auto config = loadSettings();
    auto settings = new HTTPServerSettings;
    settings.bindAddresses = [config.host];
    settings.port = config.port;
    listenHTTP(settings, createRouter());
    runApplication();
}
`);
    add("Containerfile", `FROM debian:bookworm-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends ldc dub libssl-dev zlib1g-dev ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
RUN dub build --compiler=ldc2 --build=release

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends libssl3 zlib1g libphobos2-ldc-shared100 ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=build /src/build/service /usr/local/bin/service
USER 65532:65532
ENV UIM_HOST=0.0.0.0 UIM_PORT=8080
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/service"]
`);
    add("README.md", `# @PROJECT@

Generated read-only vibe.d service using a small clean-hexagonal example.
Run dub build --compiler=ldc2 and dub test --compiler=ldc2.
Start ./build/service; UIM_HOST defaults to 127.0.0.1 and UIM_PORT to 8080.
GET /health, /ready and /api/v1/items. Readiness is static for this demo.
No authentication, persistence, TLS termination or production accreditation included.
Containerfile is a starting point, uses network during image build, and requires validation before deployment. The generator itself is offline; first DUB build needs cached dependencies or an approved package mirror.
`);
    add("docs/architecture.md", `# Architecture

Domain entity and repository port have no HTTP dependencies. Application use case consumes the port. Memory adapter implements it. HTTP routes compose a fresh demonstration adapter per request; replace composition with injected production adapters later. Main configures server. No database or shared mutable state. Add authentication, authorization, real readiness and persistence before operational use.
`);
    add(".github/workflows/ci.yml", `name: Service CI
on: [push, pull_request]
permissions:
  contents: read
jobs:
  build:
    runs-on: ubuntu-latest
    strategy:
      matrix:
        compiler: [ldc-latest, dmd-latest]
    steps:
      - uses: actions/checkout@v4
      - uses: dlang-community/setup-dlang@v2
        with:
          compiler: ${{ matrix.compiler }}
      - run: dub build --compiler="$DC"
      - run: dub test --compiler="$DC"
`);
    return plan;
}
