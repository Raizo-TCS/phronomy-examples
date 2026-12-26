# 28_filter

## Purpose

Show where an Agent can block user input, mask a Tool result before the
next model request and mask the final answer before the application reads it.

## Scenarios

1. Call `PiiMaskFilter` directly on a synthetic email address.
2. Register `SecretBlockingFilter` on one Agent. A request containing
   `TOP-SECRET` raises `Phronomy::FilterBlockError` before any model call.
3. For customer 42, register a Tool-specific mask with
   `add_tool_result_filter(CustomerLookupTool, PiiMaskFilter.new)`.
4. For customer 99, use the reusable `SafeCustomerAgent` policy. It declares
   `input_filter`, `tool_result_filter` and `output_filter` on the class.

## Acceptance criteria

Each lookup uses the shared validator's limit of four attempts. Every attempt
creates a new Agent in its own scope and collects its own public
`:tool_result` events. Release the Agent before validating the attempt.

Require exactly one `customer_lookup` result for the requested customer and
compare the final answer independently with the complete masked record. Ignore
only surrounding whitespace in the answer. An answer containing just the
customer ID or the redaction marker fails. A previous attempt cannot supply
the required Tool event.

For example, both checks for customer 99 must yield this line.

```text
customer=99; email=[EMAIL REDACTED]; tier=gold
```

## Verification

Use the fixed HTTP responses in `spec/execution_examples_spec.rb` to inspect
the masked Tool message sent to the model. Supply a different, unmasked
synthetic address in the model reply to exercise the output filter separately.
Check retries with missing, duplicate and wrong-customer Tool results.

Run the live example to check whether the configured model calls the Tool
and returns the complete record. A model that copies an already masked
record does not exercise replacement of a new address in the final answer.
