# EMF metadata export (Batch 42.6)

`uim generate metadata Material --project sample --field id:UUID --field quantity:long [--key id] [--dry-run]`

Generate the corresponding entity first for a write operation. The field list must match the unchanged generated entity. Output: `metadata/entity_material.json`, a deterministic Foundation model catalog (format `uim.emf.model-catalog`, schemaVersion `0.1`, one entity). The dry run prints the path and JSON without writing. Writes are exclusive; existing files and symlink directories are refused. This is a trusted local project workflow, not a sandbox against concurrent filesystem changes. The export does not infer relationships or alter D or SQL source. The generated projects remain Foundation-independent. Existing generator CLI commands are unchanged.

For Phase 0.3.7a, use `--keys field,field,...` to declare 2–8 ordered identity components instead of `--key`. See [Composite identities](composite-identities.md).
