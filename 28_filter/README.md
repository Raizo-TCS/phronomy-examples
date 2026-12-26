# 28 — Filters: explicit trust boundaries

Filters are public transformation/blocking hooks around Agent execution.

The example covers three distinct boundaries:

```text
user input
   ↓ input Filter
Agent / LLM
   ↓
Tool call
   ↓ tool-result Filter
LLM follow-up
   ↓ output Filter
application
```

## Public APIs demonstrated

Instance-specific policy:

```ruby
agent.add_input_filter(filter)
agent.add_output_filter(filter)
agent.add_tool_result_filter(ToolClass, filter) # scoped instance filter
```

Class-level reusable policy:

```ruby
input_filter filter
output_filter filter
tool_result_filter filter
```

A filter can transform a value or stop the boundary with `block!`, which raises
`Phronomy::FilterBlockError`.

The example deliberately avoids private Agent preparation APIs. Tool-result
filtering is demonstrated by running a real Agent tool call and inspecting the
public `:tool_result` lifecycle event.

## Verifying a lookup

Both Agents ask the model to call `customer_lookup` once and copy the entire
result as plain text, preserving the customer, email and tier. For customer 99,
the expected record is `customer=99; email=[EMAIL REDACTED]; tier=gold`.

Each validation attempt creates a fresh Agent and event list. The example checks
the masked Tool result and the final answer separately. A retry cannot reuse a
previous conversation or count an earlier Tool call.

Run both checks from the repository root with the usual example configuration.

```bash
bundle exec rspec spec/execution_examples_spec.rb -e 28_filter
bundle exec ruby 28_filter/run.rb
```

The offline test supplies a new synthetic email address in the model's reply
to exercise the class-level output filter even when the Tool result was
already masked. The live run checks that the model follows the copying
instruction. See the [example specification](../spec/28_filter.md).
