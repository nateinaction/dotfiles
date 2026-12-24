---
name: go
description: Go conventions and tooling (logging, context, testing, lint, dependencies, database). Use when writing or reviewing Go code, or setting up a Go project.
---

# Go

- **Logging:** `log/slog`, structured, on stderr.
- **Context:** any function that does I/O takes a `ctx`.
- **Pub/Sub:** Watermill (`watermill-googlecloud`), one filtered subscription per
  consumer rather than consuming everything and discarding most.

## Testing

- Ginkgo/Gomega for all tests, including simple unit tests:
  `go run github.com/onsi/ginkgo/v2/ginkgo -r --procs=8 --race --randomize-all`.
  `go run` pins Ginkgo to the `go.mod` version; hooks, CI, and local runs use
  this one command.
- Prefer in-memory stores and services to mocks (`pstest` for Pub/Sub, no
  emulator in CI). A mock that must exist is generated with `moq`.
- Coverage is at least 60%, checked in CI from the Ginkgo coverprofile,
  generated code excluded. In a repo already below that, new and changed code
  still meets it.

## Read when

| File | Read it when |
| --- | --- |
| [references/setup.md](references/setup.md) | starting a project, or changing its lint, hooks, or flake |
| [references/dependencies.md](references/dependencies.md) | adding or reviewing a dependency |
| [references/database.md](references/database.md) | writing database code or migrations |
