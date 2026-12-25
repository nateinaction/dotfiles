---
name: code-style
description: House style (functional design plus Power of 10 rigor) for code. Use when writing, refactoring, or reviewing code in any language, shell included, or designing a module or API.
---

# Code style

*Design* is a functional style; *Rigor* adapts JPL's [Power of
10](https://en.wikipedia.org/wiki/The_Power_of_10:_Rules_for_Developing_Safety-Critical_Code).
Where they pull against each other, rigor wins: explicit limits over "it
terminates in practice."

**Scope.** In an existing codebase its conventions win: match the surrounding
style, and keep changes inside the scope of the task. Don't refactor toward this
document unless asked — a file half-converted to a style the rest of the repo
doesn't share is worse than either style alone. Where a framework requires a
shape these rules forbid — a model class, an inherited handler, a decorator that
registers something — write the shape the framework requires and keep the logic
out of it. Where following a rule would make the code worse, don't follow it:
name the rule and the reason in a comment at the site. A deviation you can point
at is fine; the unmarked ones are what these rules exist to catch.

## Design

The organizing principle is Rich Hickey's *simple* over *easy*: prefer
constructs that keep independent things independent, even when a more entangled
one is the idiomatic reflex.

- **Logic lives in pure functions.** Namespaces of top-level functions that take
  data and return data. No classes carrying state, no `self`, no singletons, no
  ambient globals. A closure may capture values, never a mutable binding.
  Pass a client in; don't construct it in the function that uses it.
- **State is pushed to the edge.** A thin imperative shell reads the world,
  calls a pure core, writes the result back. Where mutable state is
  unavoidable: one managed reference, updated by a pure transition function.
  Config is parsed at the edge and passed in as data.
- **Effects are idempotent and deterministic.** Every effect is safe to apply
  twice; the program's *output* is reproducible, not just its functions.
- **Schema changes are migrations**, and a merged migration is never edited.
- **Data over ceremony.** Plain data: maps, records, sets, sequences. Sum types
  and exhaustive matching over inheritance hierarchies. Never implementation
  inheritance. Declarative data manipulation over an ORM. Rules and data tables
  over sprawling conditionals.
- **Compose small functions.** Errors as values, handled where there's context
  to decide. Interfaces defined at the consumer, one or two operations wide.
  Tests use pure functions and real values rather than mocks.
- **Concurrency is scoped.** Tasks are awaited by the scope that spawned them;
  cancellation and deadlines propagate; share by communicating over bounded
  channels. Reach for it to cut latency, not to decouple code.
- **Log from the shell**, structured key-value, one event per outcome, an error
  logged once where it's handled.

## Rigor

1. **Keep control flow simple and analyzable.** No `goto`, no non-local jumps,
   no exception-as-control-flow.
2. **Bound every loop** that isn't iterating a finite collection: max attempts,
   a deadline, or a cancellation signal, visible at the loop.
3. **Bound resource use.** No unbounded buffers, queues, caches, fan-out, or
   response accumulation. Cap request bodies; stream instead of slurping.
4. **Keep functions short.** One screen, ~60 lines, one level of abstraction.
5. **Assert your invariants.** Make illegal states unrepresentable first;
   assert what types can't express, without side effects. Anything that *can* be
   false at runtime is an error value, not an assertion. Never an empty `catch`.
6. **Declare at the smallest possible scope.** No package-level mutable
   variables, no reused scratch bindings, no values declared far from use.
7. **Check every return value; validate every parameter.** Never discard an
   error; if ignoring a result is correct, say why in a comment. Parse boundary
   input into types the core can trust.
8. **Limit metaprogramming.** Macros, reflection, monkey-patching, and dynamic
   dispatch tricks defeat the reader and the analyzer. Generated code is checked
   in and reviewed.
9. **Limit indirection.** Dispatch traceable by reading: not an opaque callback
   table, an import-side-effect registry, or a handler resolved from a string.
10. **Compile and lint at maximum strictness from day one.** Warnings as errors
    in CI. Fix the warning; never silence it without a written reason.

**Iteration, in preference order:** a named `map`/`filter`/`fold` or
comprehension over a collection you hold → a bounded `for` → an iterator or
streaming pipeline → recursion, only when structural or guaranteed-tail.

**Untrusted input and secrets:** everything crossing the boundary (including
responses from services you don't own) is untrusted until parsed and
size-bounded. Never concatenate input into a query, command line, path, or
template. Secrets are read at the edge and passed inward as values: never
committed, defaulted in code, put in fixtures or comments, or logged. Fail
closed. Don't roll your own crypto.

## References

Read a file only when its row matches the task.

| File | Read it when |
| --- | --- |
| `references/design.md` | designing a new module or service, or adding shared state, concurrency, retried effects, or logging |
| `references/comments.md` | writing doc comments or in-body comments, or reviewing naming and comments |
| `references/loops.md` | writing a retry, poll, paging loop, generator, stream, or recursion |
| `references/enums.md` | modeling a closed set of states, or putting an enum in a schema or wire format |
| `references/api.md` | designing or changing an API |
| `references/shell.md` | considering, writing, or reviewing a shell script |
