# Model-driven CLI (Batch 42.7b)

Use `uim generate entity --model metadata/entity_material.json --project sample` or the repository, usecase, schema and persistence generators with the same model. Schema requires `--database sqlite|postgres`; persistence currently requires `--database memory`. The model supplies entity name, exact field types and identity; explicit field/key overrides are rejected. The model path must be a regular non-symlink file; reads are bounded to 1 MiB. Existing generator validation and write rules are reused. Repository and use-case generation do not independently verify every existing source field against the model; compile and review generated projects. Model mode is selected only when `--model` immediately follows the generator name. Existing command syntax remains supported.

## SQLite persistence (42.7d)

Model mode forwards exact fields and identity to the existing SQLite renderer when `--database sqlite` is selected. Generate the matching SQLite schema and repository first, with identical `--unique` options if used. Memory adapters still receive only the identity. The integration test exercises generated SQLite CRUD and reopening the database. PostgreSQL persistence is not enabled by this change.

## Model consistency gate (42.7e)

Before non-dry-run dependent model-mode generation, the existing entity must match canonical rendering byte-for-byte. Use case and persistence generation also require the canonical repository and key. Custom sources are intentionally rejected rather than overwritten or guessed. Dry runs and the legacy non-model CLI retain their previous behavior. Integration tests exercise rejection of modified entity and repository files.

## Composite identities (0.3.7a–d)

Model mode preserves ordered composite identities for entity, repository, use case, JSON, memory persistence, SQLite/PostgreSQL schema and persistence, typed HTTP read adapters, and explicitly registered HTTP read endpoints using the v1 composite key codec. See [Composite identities](composite-identities.md).

## OpenAPI read contract (0.3.8a)

Model mode forwards the same fields, ordered identity and explicit projection to `generate openapi`, with the additional required `--route /api/entity/:id`. Preview is raw JSON for tooling, write requires the existing canonical read endpoint. See [OpenAPI generator](openapi-generator.md).
