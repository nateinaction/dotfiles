# Shell scripts

- **Fail closed.** A missing, empty, or invalid input grants nothing, and a
  default is empty, never a wildcard.
- **Validate and cap input lists** with an explicit number. Sort and
  deduplicate what gets rendered.
- **Poll loops** have a fixed interval, retry on the next tick, and exit when
  the parent process does.
- **Separate logic from effects** (rendering and validating from applying), so
  the logic is testable with a stub.
- Say in the PR which tests you did not run.
