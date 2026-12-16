# Foundation integration (Batch 42.4)

Developer consumes Foundation at immutable commit `ededb0c9518836f70333ca8b211225375367c756`, the Framework Phase 2.8.1 integration baseline. This is intentionally not a floating branch or the latest Foundation revision.

The entity, repository, use-case and SQL schema renderers use `uim.foundation.strings.lower.lower` after existing ASCII identifier validation. Unicode input remains disallowed by the generator; SQL identifier collision checks and reserved-word checks remain unchanged. The generated D and SQL outputs and CLI contract are unchanged. Generated projects do not acquire a Foundation dependency.

The developer executable depends directly on Foundation, not Framework. Existing LDC/DMD unit tests and generated-project integration tests remain required. Future model adapters must preserve the generator's reserved identifier and key rules; EMF is not yet a runtime replacement for its input model.

## Batch 42.5: explicit EMF projection

The new `toEmfMetadata` adapter projects validated Developer models into Foundation descriptors, with an explicit single key (default `id`). Exact generator type tokens are preserved in `typeName`; this is a local adapter convention, not a general EMF wire-type contract. UUID is untagged, Date and SysTime are aggregates. Required fields reflect the current SQL NOT NULL policy, not D runtime validation. Foundation export validates the descriptor. Existing keyless entity generation remains unchanged. No reverse importer, relationship inference, constraints or CLI behavior changes are introduced. Unit tests cover every supported type, identity and rejection cases.
