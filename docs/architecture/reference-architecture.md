# UIM Developer Tools — Reference Architecture 0.1

The CLI is a development-time tool, never a required application runtime dependency. Namespace uim.developer; executable uim; DUB package uim-developer.

## Current structure
- app.d: process entry and stdout/stderr adapter.
- application.d: command routing.
- cli/registry.d: explicit command descriptors, registry, result and dispatch.
- cli/commands.d: built-in version and local environment checks.
- versioning.d: development version.

The initial package uses Phobos only. Future foundation integration must pin a verified compatible release; no dependency on unmerged Foundation branches. Command handlers receive arguments and return explicit output/error/exit code. Future filesystem/process ports must isolate side effects from generation and modeling.

## Principles
Offline first; local templates; reproducible generation; no implicit network downloads; non-destructive writes by default; no shell interpolation; explicit paths; testable application services; human-readable output; least privilege; no runtime dependency on developer tools. Linux/LDC reference, DMD compatibility.

## Roadmap
0.2 scaffolding and deterministic file plans (dry-run, refuse overwrite, validate paths); 0.3 typed entity/repository/use-case generation; 0.4 dependency architecture checks; 0.5 model metadata; 0.6 vibe.d/Tabler and Neko/AIS integration templates; 0.7 quality tooling; 0.8 workspace/build; 0.9 plugins; 1.0 stabilization. No empty placeholder packages. All future capabilities require implementation and tests.
