# Design

Detail behind the *Design* rules in `SKILL.md`.

## Pure functions

- A result depends only on the arguments. Needing the clock, filesystem,
  network, environment, or randomness means the decision belongs to the caller:
  take the value as an argument.
- Use a class only where the language or framework requires one (exceptions,
  framework entrypoints, trait implementations), as a thin carrier or adapter.
- A closure used to keep a counter, cache, or accumulator is an object with the
  receiver hidden. State that must change goes in the managed reference.

## State at the edge

- The shell is `main`, request handlers, CLI entrypoints, job runners.
- A test that needs heavy mocking means state is in the wrong place; fix the
  design, not the test.
- No hidden caches; memoization is explicit and lives at the edge.
- Construct new data with persistent collections, which share unchanged parts.
  Where only mutable collections exist, build the value once in a local and hand
  it out immutably rather than copying on every update.

## Idempotent effects

- Retries, resumed jobs, and replayed webhooks run effects again. Upsert keyed
  by a caller-supplied id rather than blind insert. Make transitions absorbing:
  set the balance to a value, don't increment it.
- Where an effect can't be repeated (charging a card, sending mail, launching a
  job), give it an idempotency key recorded in the same transaction as the
  effect.

## Deterministic output

- Map and set iteration order, timestamps, generated ids, unstable sorts, and
  concurrent completion order leak nondeterminism. Sort before emitting, seed
  generators, sort stably where results are compared, and pass the clock and id
  source as arguments.
- The bar: anything a test, diff, log, or cache key observes is byte-identical
  across runs on the same input.

## Concurrency

- No fire-and-forget. A concurrent call takes the caller's cancellation signal
  or deadline and passes it down.
- Tasks exchange immutable values over bounded channels. Locks are the fallback:
  one lock guards one named thing, taken in a documented order.

## Logging

- Logs are output, so the determinism bar applies. A pure core returns what
  happened and lets the edge decide whether to record it.
- Record the decision and the inputs it turned on, not a trace of every step.
  Logging *and* returning an error records one failure at every frame.
- Never log secrets, tokens, or personal data. Log the id, not the record.

## Composition

- Partial application may bind configuration, a client, or a limit at the edge.
  Stop there: no point-free chains, curried-by-default signatures, or combinator
  towers.
- Name an operation with a small interface and accept it as a parameter.
  Components that shouldn't know about each other talk through queues or
  channels.
