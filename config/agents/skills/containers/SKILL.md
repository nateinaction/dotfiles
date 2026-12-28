---
name: containers
description: Container image health checks, tests, and releases. Use when writing or reviewing a Dockerfile, container image, or its probes.
---

# Container images

- Liveness checks cover every long-running process in the container, helper
  scripts included.
- Test cases go in `tests.yaml` (container-structure-test). Say in the PR which
  tests you did not run.
- An image release is a GitHub release tag (`vX.Y.Z`).
