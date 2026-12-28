# Loop semantics

Detail behind the loop bound and iteration order in `SKILL.md`.

**Recursion** is for when the alternative is materially worse, usually a
tree-shaped structure. Never let its depth be a function of untrusted input, and
say in a comment what bounds it.

**Generating a sequence is a loop too.** Producing values from a seed — paging
an API, expanding a frontier, retrying with backoff — gets the same treatment
as consuming one: prefer a named unfold or generator that yields values and
lets the caller bound the take, over a `while` loop pushing into a list the
body also owns. The generator states how the next value is derived; the caller
states how many it wants. Neither hides the other's job.

**Laziness defers work, not the bound.** A lazy sequence, generator, or stream
is the right tool when the data shouldn't be materialized at once — but it
moves the moment of evaluation away from the code that reads like it does the
work, which is where unbounded consumption hides. So: force at a boundary you
can name. Take a bounded prefix before collecting, and never let a lazy value
escape the scope that owns its resources — a stream over an open file or
connection is consumed and closed in the function that opened it, never
returned to a caller who can't see what it holds. Infinite sequences are fine
as definitions and never as values you hand across an interface.

A bound on attempts is only safe if the attempts are repeatable. Adding a retry
to a non-idempotent effect converts a transient failure into a duplicate — see
the idempotency rules in `design.md`.

**Keep the bound and the state out of the body.** No mutation of anything
declared outside the loop, no accumulating into a shared buffer, no
`break`-to-a-label control flow. A loop that computes a value should look like
one — build the result and return it.
