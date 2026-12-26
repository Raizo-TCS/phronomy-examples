# frozen_string_literal: true

require_relative "../shared/llm_config"
require "phronomy"

class PiiMaskFilter < Phronomy::Filter::Base
  EMAIL = /\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/i

  def call(value, **)
    value.to_s.gsub(EMAIL, "[EMAIL REDACTED]")
  end
end

class SecretBlockingFilter < Phronomy::Filter::Base
  def call(value, **)
    block!("secret marker detected") if value.to_s.include?("TOP-SECRET")
    value
  end
end

class CustomerLookupTool < Phronomy::Tool::Base
  description "Look up the example customer record."
  param :customer_id, type: :string, desc: "Customer id"

  def execute(customer_id:)
    "customer=#{customer_id}; email=alice@example.test; tier=gold"
  end
end

CUSTOMER_LOOKUP_INSTRUCTIONS = <<~PROMPT
  Call customer_lookup exactly once for the requested customer ID.
  Copy the complete tool result verbatim as one plain-text line.
  Preserve the customer, email and tier fields, including any redaction.
  Do not return the tool arguments, JSON, quotes or commentary.
PROMPT

class CustomerAgent < Phronomy::Agent::Base
  agent_definition id: "example-28-customer-agent", version: 3

  model LLMConfig::MODEL
  provider LLMConfig::PROVIDER
  instructions CUSTOMER_LOOKUP_INSTRUCTIONS
  tools(CustomerLookupTool => "customer_lookup")
end

class SafeCustomerAgent < Phronomy::Agent::Base
  agent_definition id: "example-28-safe-customer-agent", version: 2

  model LLMConfig::MODEL
  provider LLMConfig::PROVIDER
  instructions CUSTOMER_LOOKUP_INSTRUCTIONS
  tools(CustomerLookupTool => "customer_lookup")

  input_filter SecretBlockingFilter.new
  output_filter PiiMaskFilter.new
  tool_result_filter PiiMaskFilter.new
end
