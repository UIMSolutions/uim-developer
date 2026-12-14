# UIM Developer Tools

**Accelerate development.**

Native developer toolchain for UIM and Neko applications. Offline-first, modular and independent of application runtime infrastructure.

## Bootstrap 0.1.0 (development)

Requires DUB and LDC or DMD. No external DUB dependencies.

```sh
dub build --compiler=ldc2
dub test --compiler=ldc2
./bin/uim --help
./bin/uim --version
./bin/uim doctor
```

Implemented: help, version, POSIX doctor (PATH/executable inspection, no subprocesses or network). Exit codes: 0 success, 1 environment check failed, 2 invalid command or arguments. Doctor does not verify compiler versions or actual compilation.

Planned: project scaffolding, local templates, code generation, architecture checks, Neko developer kit, workspace and plugins. See [architecture](docs/architecture/reference-architecture.md).

Apache-2.0. No release published yet.
