# Strict Developer model import (Batch 42.7a)

The `importModelCatalog` API accepts the canonical single-entity subset produced by Developer's metadata exporter. Maximum input 1 MiB, 1 entity, 1–8 ordered identities (as of 0.3.7a), 1–256 fields. Exact supported type tokens and field order are retained. The model is reconstructed and validated through Foundation, then re-exported and compared structurally and byte-for-byte (ignoring surrounding whitespace). This deliberately rejects noncanonical JSON, unknown properties, duplicate keys, relationships, constraints, optional fields and unsupported types instead of silently dropping them. General EMF catalog interchange is not yet supported. Existing CLI and generators remain unchanged; model-driven CLI dispatch is the next increment.

Phase 0.3.7a extends the canonical subset to 1–8 ordered identities, preserving all other restrictions. See [Composite identities](composite-identities.md).
