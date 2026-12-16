# Async result composition and majority voting

`basic` is the minimal example. It groups Agent invocation, per-vote conversion,
fan-in, and the decision in one expression. `evaluated` adds an asynchronous
evaluation step to every JOB with `flat_map`.

```bash
bundle exec ruby 32_async_composition/run.rb basic
bundle exec ruby 32_async_composition/run.rb evaluated
```

Configure a Provider with the repository's shared LLM settings first. These
commands make three and six LLM requests respectively. Progress notifications
use the listener attached when each Agent is constructed.

The app chooses what to return from each JOB. Basic mode returns a parsed vote;
evaluated mode returns the evaluator's parsed vote. Invocation.compose_async tracks these
final results and returns an input-order `Execution::Outcome` array. It does
not choose the interpretation of a vote or a majority rule. This example
requires more than half of all registered votes for a decision. Errors count
as abstentions; empty input and ties are inconclusive. Correlated model answers
can agree and still be wrong, so the result is a voting decision, not a guarantee.

The 30-second invocation timeout ends at fan-in. The outer `map` performs the
decision after that scope. If it needs slow I/O, attach an outer `flat_map` and
give that operation its own timeout:

```ruby
require "json"

saved = AsyncMajority.run_async(agents, question: question).flat_map do |report|
  Phronomy::Invocation.run_async(timeout: 5) do
    File.write("decision.json", JSON.generate(report.slice(:decision, :counts)))
    report
  end
end
report = saved.wait_result
```

This adds a separate five-second budget; it does not extend the fan-in deadline.
Invocation.run_async uses the existing OffloadPool. The app selects that boundary because
file I/O can block. A timeout reports logical failure and does not roll back a
write or guarantee that a running worker has stopped.

For results already started elsewhere, `AsyncResult.all_settled(results)` only
observes them. Within a new composition, use `invocation.observe(result).map { ... }`
to put new per-JOB transformations in that scope without cancelling the source.
If a JOB starts two required operations, return a result that waits for both;
unreturned work is not automatically registered as another JOB.

## Synchronous file operations

Run `bundle exec ruby 32_async_composition/files.rb` without a provider.
A single read returns the file contents. Two paths with a common block
produce ordered outcomes. An array of lambdas allows different operations,
such as reading one file and checking another file's size. The caller can
start all three invocations before collecting their results.
The API requires the development core selected through PHRONOMY_PATH.

## Agent lifetime

The CLI now places Agent creation and the complete result composition inside `Agent.open_scope`. This lifetime scope is distinct from the cancellation/deadline group built by `Invocation.compose_async`. Neither a cancelled result nor a deadline proves physical child work has stopped. An unsafe release is refused; the original error remains primary, and the remaining live owner is identified in cleanup diagnostics.

See [DX05-E scope migration](../docs/dx05-agent-scope-examples.md).
