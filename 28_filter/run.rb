#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "../shared/llm_config"
require_relative "../shared/output_validator"
require_relative "agents"

module FilterDemo
  def self.lookup(agent_class, customer_id, &configure)
    expected = "customer=#{customer_id}; email=[EMAIL REDACTED]; tier=gold"
    check = ->(attempt) { valid_lookup?(attempt, expected) }

    OutputValidator.validate("masked lookup for customer #{customer_id}", check: check) do
      # Each attempt owns its conversation and the evidence used to validate it.
      tool_results = []
      listener = lambda do |event|
        if event.type == :tool_result && event.payload[:tool_name] == "customer_lookup"
          tool_results << event.payload[:tool_result]
        end
      end
      result = Phronomy::Agent.open_scope do |agents|
        agent = agents.create(agent_class, on_event: listener)
        configure&.call(agent)
        agent.invoke("Look up customer #{customer_id} with customer_lookup. Copy the entire result unchanged.")
      end
      answer = result.fetch(:output)
      # OutputValidator logs :output on failure. Never log an unchecked reply.
      summary = "answer_chars=#{answer.to_s.length}, customer_lookup_results=#{tool_results.size}"
      {tool_results: tool_results, answer: answer, output: summary}
    end
  end

  def self.valid_lookup?(attempt, expected)
    tool_ok = attempt[:tool_results] == [expected]
    answer_ok = attempt[:answer].to_s.strip == expected
    count = attempt[:tool_results].size
    if count != 1
      warn "Expected one customer_lookup result, got #{count}"
    elsif !tool_ok
      warn "The Tool result did not match the requested masked record"
    end
    warn "The final answer did not preserve the complete masked record" unless answer_ok
    tool_ok && answer_ok
  end
end

puts "=== 28 Filters ==="
puts

puts "--- 1. A Filter is independently testable ---"
mask = PiiMaskFilter.new
puts mask.call("Contact alice@example.test for help.")
puts

puts "--- 2. Per-instance input Filter can block before the LLM ---"
begin
  Phronomy::Agent.open_scope do |agents|
    agent = agents.create(CustomerAgent)
    agent.add_input_filter(SecretBlockingFilter.new)
    agent.invoke("TOP-SECRET: look up customer 42")
  end
rescue Phronomy::FilterBlockError => e
  puts "Blocked: #{e.message}"
end
puts

puts "--- 3. Tool-result Filter transforms data at the capability boundary ---"
scoped = FilterDemo.lookup(CustomerAgent, "42") do |agent|
  agent.add_tool_result_filter(CustomerLookupTool, PiiMaskFilter.new)
end
puts "Filtered tool result: #{scoped[:tool_results].first}"
puts "Final Agent output:   #{scoped[:answer]}"
puts

puts "--- 4. Class-level Filters define a reusable policy ---"
safe = FilterDemo.lookup(SafeCustomerAgent, "99")
puts "Tool result: #{safe[:tool_results].first}"
puts "Output:      #{safe[:answer]}"
