# UIM Developer Tools

**Accelerate development.**

Native developer toolchain for UIM and Neko applications. Offline-first, modular and independent of application runtime infrastructure.

## Project scaffolding 0.2.0 (development)

Requires DUB and LDC or DMD. The developer tool pins UIM Foundation 0.3.0 and UIM Framework 26.12.4. The first dependency resolution needs a registry or populated cache. Generated templates retain their own independent dependency declarations.

```sh
dub build --compiler=ldc2
dub test --compiler=ldc2
./bin/uim --help
./bin/uim --version
./bin/uim doctor
```

Implemented: help, version, POSIX doctor (PATH/executable inspection, no subprocesses or network). Exit codes: 0 success, 1 environment check failed, 2 invalid command or arguments. Doctor does not verify compiler versions or actual compilation.

Planned: external local templates, code generation, architecture checks, Neko developer kit, workspace and plugins. See [architecture](docs/architecture/reference-architecture.md).

Apache-2.0. No release published yet.

## Generate a project

```sh
./bin/uim new library my-library --dry-run
./bin/uim new library my-library
./bin/uim new application my-app
```

Built-in deterministic templates; no network or dependency installation. Names are lowercase ASCII letters, digits and hyphens, beginning with a letter. New directory only; no overwrite or force option. Library module prefix is project_. Dry-run does not touch the filesystem. On write failure a partial newly created directory may remain; inspect it before removing. Use a trusted parent directory, not a concurrently modified shared directory. Exit 1 also indicates filesystem errors.

## vibe.d service template

`uim new service my-service [--dry-run]` generates a read-only clean-hexagonal example using vibe-d ~>0.10.7 (0.10.x). Generator remains offline; dependency resolution/build needs cache or mirror. Includes health/readiness/items routes, environment settings, tests, CI and a preliminary Containerfile (image build not verified by CI). No production security or database.

## Offline Tabler webapp

`uim new webapp my-webapp [--dry-run]` extends the service template with a responsive dashboard, read-only item detail and local Tabler 1.7.3 CSS/JS embedded at build time. Assets and MIT license are copied into generated projects. No runtime CDN. CRUD and search now supported; local single-user demo only, no authentication or durable persistence. First DUB build still needs dependencies. See [webapp architecture](docs/architecture/webapp-template.md).

## SQLite webapp

`uim new webapp my-app --database sqlite` (optional --dry-run). Defaults to memory otherwise. SQLite uses native libsqlite3, parameterized statements and per-operation connections. Set UIM_DB_PATH to a persistent writable file; new database starts empty. PostgreSQL available in a separate generated variant. Local demo only; no auth or encryption. See docs/architecture/sqlite-template.md.

SQLite-generated webapps support UIM_DATABASE=sqlite (default) or memory at startup. Schema migrations run transactionally before listening, use PRAGMA user_version, and reject newer schemas. Back up existing databases before upgrading. No downgrade support.

## PostgreSQL webapp

`uim new webapp my-app --database postgres` generates a webapp supporting postgres (default), sqlite and memory at startup. Native libpq and SQLite libraries required. Configure PostgreSQL via PG* environment and password file. Dedicated database, trusted search_path and migration privileges required. Local demo only; no application authentication.

## Neko application starter

`uim new neko-app neko-material --database sqlite` generates the standalone Neko profile, default SQLite (memory and postgres also selectable), integration contract and prototype event metadata. No Neko Platform dependency or active event transport. See docs/architecture/neko-app-template.md.

## Entity generation

Use [model preview](docs/architecture/model-preview.md) to review both D and JSON without writing any files. Try `uim model preview Vehicle --project fleet --field id:long --field plate:string`.

From an existing generated service/webapp/neko-app root: `uim generate entity Material --project neko-material --field id:UUID --field description:string --field quantity:long`. Add `--dry-run` to preview. Uses existing domain directories; no overwrite. See docs/architecture/entity-generator.md.

## Repository generation

After generating an entity, run `uim generate repository Material --project neko-material` (default key `id`, or `--key materialNumber`). The key type is derived from the entity at compile time. Add `--dry-run` for preview. Generates a domain interface only, not a database adapter.

## Use case generation

After generating an entity and repository, run `uim generate usecase Material --project neko-material` (or add `--dry-run`). Generates a constructor-injected CRUD application service with typed outcomes, optional validation callback and repository test double. No domain-specific validation, automatic HTTP wiring, or persistence adapter. See docs/architecture/usecase-generator.md.

## SQL schema generation

`uim generate schema Material --project neko-material --database sqlite --field id:UUID --field description:string --unique description` generates initial DDL for an unchanged generated entity with matching fields. Use postgres for PostgreSQL, --key to select the primary key, --dry-run to preview. Never executes SQL. See docs/architecture/schema-generator.md.

## Persistence generation

`uim generate persistence Material --project neko-material --database memory` generates an instance-local in-memory adapter for the canonical generated repository. Use the same `--key` as the repository. No SQL or runtime registration; see docs/architecture/persistence-generator.md.

SQLite persistence generation: see [SQLite repository generator](docs/architecture/sqlite-repository-generator.md). Requires matching entity, repository, schema and SQLite runtime modules; schema application is explicit.


## MOSA component manifest inspection (preliminary)

```sh
./bin/uim mosa inspect component.json
```

Offline structural inspection of the [Neko MOSA 0.1 component schema](https://github.com/UIMSolutions/neko-platform/blob/83b01e618b9df34d4ba3cb1505403a0ccb92f151/docs/architecture/mosa/schemas/component.schema.json). Exit 0: preliminary checks passed; 1: structural violations; 2: invalid arguments, unreadable file or invalid JSON. It does not evaluate arbitrary JSON Schema, inspect evidence, authorize deployment or certify compliance. Neko Platform owns the authoritative schema; no runtime infrastructure or new package dependency is introduced.

## Optional JSON request validation

Use `uim new service sample --json-requests` (also supported for webapp and neko-app), or explicitly add `dependency "uim-foundation:json" version="0.3.0"` to an existing generated project's `dub.sdl` and run `uim generate request --project sample`. The optional, shared HTTP module bounds body size and JSON depth, requires JSON objects and UTF-8, and composes with generated field codecs. Default projects acquire no new dependency. No automatic route registration; strict duplicate-key handling and error mapping remain separate. See [HTTP request validation](docs/architecture/http-request-validation.md).

## Optional HTTP error mapping

New `--json-requests` projects also include `httpproblem.d`. For an earlier opted-in project run `uim generate problem --project sample` after reviewing the canonical request runtime. The adapter maps transport validation and Foundation error categories to fixed Problem Details responses, without exposing internal error text or registering routes. See [HTTP error mapping](docs/architecture/http-problem-mapping.md).

## Explicit single-record HTTP reads

After generating an entity, repository, use case, and the shared JSON core (via `uim generate json`), opt in to the read adapter in a project with the HTTP problem runtime. For example, `uim generate read --model metadata/entity_material.json --project sample --expose id --expose description`. Only explicitly selected fields are serialized. A typed key and a non-null authorization policy are required; the caller must authenticate, scope the repository and wire the route itself. No list, mutation, or automatic route registration. See [Single-record HTTP read adapter](docs/architecture/http-read-adapter.md).

## Optional typed HTTP key codec

New `--json-requests` projects include `httpkey.d`. Upgrade an earlier opted-in project with `uim generate key --project sample` (or preview with `--dry-run`). Parse already-decoded router parameters using `tryParseHttpKey!EntityKey(parameter, key)`; a false result leaves the output unchanged. String keys follow Foundation's resource-ID grammar, numeric keys use canonical decimal text, and UUIDs use canonical lowercase text. No automatic route registration, authorization or mutation. See [HTTP key codec](docs/architecture/http-key-codec.md).

## Explicit read endpoint bindings

After creating an opted-in project and its read adapter, run `uim generate read-endpoint --model metadata/entity_material.json --project sample --expose id --expose description` with the exact existing public projection. This creates a shared endpoint runtime and thin entity-specific registration function. The application must explicitly register a static route ending in `/:id` and supply a trusted per-request context resolver with a scoped use case and object authorization policy. No route is automatically registered. See [Read endpoint generator](docs/architecture/http-read-endpoint.md).

## Composite ERP identities (0.3.7a)

Use `--keys plant,number,lot` for explicit ordered metadata identities and model-driven domain repository, use case, and memory persistence generation with Foundation 0.3.0. Scalar keys remain unchanged. SQLite and PostgreSQL support composite schema and persistence; composite read adapters and explicitly registered endpoints accept full typed identities. See [Composite identities](docs/architecture/composite-identities.md).

## Composite SQL persistence (0.3.7b)

Generate a matching `schema` and `persistence` adapter with `--model ... --database sqlite|postgres` for the same ordered composite identity. Explicit manual mode accepts `--keys plant,number,lot`. Apply the reviewed schema explicitly. See [Composite identities](docs/architecture/composite-identities.md).

## Composite read adapter (0.3.7c)

Use `uim generate read --model metadata/entity_stockposition.json --project inventory --expose plant --expose quantity` in an explicitly opted-in HTTP project. Pass the full assigned typed key and a request-scoped authorization policy to the generated adapter. The read adapter itself does not parse URLs or register routes. See [Single-record HTTP read adapter](docs/architecture/http-read-adapter.md).

## Composite HTTP key codec (0.3.7d)

The shared key runtime accepts `v1~0001~0~12345678-1234-1234-1234-123456789abc` as an ordered typed composite key. Generate `read-endpoint` with the same model and projection as `read`, and explicitly register a GET route ending in `/:id` with a trusted request resolver. Existing scalar-only projects keep working; a composite endpoint requires the reviewed v1-capable key module. See [HTTP key codec](docs/architecture/http-key-codec.md).

## OpenAPI read contracts (0.3.8a)

`uim generate openapi --model metadata/entity_stockposition.json --project inventory --expose plant --expose quantity --route /api/stock/:id --dry-run` emits a pure OpenAPI 3.1 JSON preview for the planned explicitly registered GET endpoint. Omit `--dry-run` to exclusively create `docs/openapi_stockposition.json` after canonical endpoint preflight. It does not publish or register the route. See [OpenAPI generator](docs/architecture/openapi-generator.md).

## OpenAPI project bundle (0.3.8b)

Generate one project design contract with `uim generate openapi-bundle --project inventory --endpoint metadata/entity_material.json --route /api/materials/:id --expose code --endpoint metadata/entity_stockposition.json --route /api/stock/:id --expose plant --dry-run`. Without preview, all endpoints must exist canonically before creating `docs/openapi.json`. The bundle shares problem components, keeps success projections separate, and rejects duplicate routes and entity names. See [OpenAPI generator](docs/architecture/openapi-generator.md).

## Offline API contract verification (0.3.8c)

Use `uim openapi verify docs/openapi.json` and `uim openapi compare baseline.json docs/openapi.json` for deterministic JSON reports and CI gates. This is strict verification of generated read contracts, not a general OpenAPI validator or security/deployment attestation. See [the supported profile and exit codes](docs/architecture/openapi-generator.md#offline-verification-and-compatibility-038c).

### D source tools

`uim doctor` reports optional dfmt availability without launching it.
The `uim.developer.toolchain` module consolidates the compile and format
use cases from [uim-infrastructure](https://github.com/UIMSolutions/uim-infrastructure/tree/559581a8478a9d75052933589238490d9789b9ba).
The compiler accepts debug (default) or release. The formatter accepts
default or check. An omitted name becomes snippet.d. Supply an ASCII
basename ending in .d without paths or options.

Applications inject a SourceGateway. The module ships no runner or HTTP
endpoint. Treat submitted D source as executable content, including during
compilation. Use an isolated worker with explicit resource and access limits.
