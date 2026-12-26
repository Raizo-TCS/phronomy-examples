# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Example execution boundaries" do
  def run_example(name, *arguments)
    saved_arguments = ARGV.dup
    ARGV.replace(arguments)
    load File.expand_path("../#{name}/run.rb", __dir__)
  ensure
    ARGV.replace(saved_arguments)
    Object.send(:remove_const, :SEND_NODE) if name == "04_interrupt_resume" && Object.const_defined?(:SEND_NODE, false)
  end

  it "runs the basic pipeline with three independent Agent Tasks" do
    stub = ExampleChatStub.new { 'puts "Hello World from the generated program"' }
    expect { run_example("01_basic_chain") }.to output(/Language: Ruby.*Language: Python.*Language: JavaScript/m).to_stdout
    expect(stub.calls.length).to eq(3)
  end

  it "retains tracing while task_state applies the Agent output" do
    stub = ExampleChatStub.new { 'fmt.Println("Hello World from Go")' }
    expect { run_example("07_tracing") }.to output(/LLM Response.*Hello World from Go/m).to_stdout
    expect(stub.calls.length).to eq(1)
  ensure
    Phronomy.reset_configuration!
  end

  it "keeps Agent lifecycle observation separate from Workflow task completion" do
    stub = ExampleChatStub.new { "\u304a\u306f\u3088\u3046\u3054\u3056\u3044\u307e\u3059\u3002" }
    expect { run_example("26_agent_event_loop") }
      .to output(/Workflow answer:.*\u304a\u306f\u3088\u3046\u3054\u3056\u3044\u307e\u3059.*Caught:.*TimeoutError/m).to_stdout
    expect(stub.calls.length).to eq(2)
  end

  it "completes a Workflow improvement loop through task_state results" do
    responses = ["2", "Ruby enables clear, maintainable applications with expressive code and useful libraries.", "8"]
    stub = ExampleChatStub.new { |_request, index| responses.fetch(index) }
    expect { run_example("03_state_graph") }
      .to output(/Iteration 0.*Score: 2.*Iteration 1.*Score: 8.*Final text:/m).to_stdout
    expect(stub.calls.length).to eq(3)
  end

  [["no", "yes"], ["yes", "no"]].each do |workflow_answer, tool_answer|
    it "keeps Workflow approval #{workflow_answer} independent of tool approval #{tool_answer}" do
      stub = ExampleChatStub.new do |_request, index|
        case index
        when 0
          "Subject: Project completion report\n\nThe project is complete. Thank you for your support throughout the work. Please review the attached summary and share any questions."
        when 1
          ExampleChatStub.tool("publish_release", version: "2.4.0", environment: "production")
        else
          "The approved release was published to production successfully."
        end
      end
      workflow_output = workflow_answer == "yes" ? "Workflow approved=true" : "Draft was not sent."
      approved = tool_answer == "yes"
      expected = /#{Regexp.escape(workflow_output)}.*Original AsyncResult done:  false.*Tool approved:       #{approved}.*Execution rejected:  #{!approved}.*Original AsyncResult done:  true/m
      expect { run_example("04_interrupt_resume", workflow_answer, tool_answer) }.to output(expected).to_stdout
      expect(stub.calls.length).to eq(approved ? 3 : 2)
    end
  end

  it "retrieves actual local documents before answering the RAG example" do
    stub = ExampleChatStub.new do |request, index|
      if index.zero?
        ExampleChatStub.tool("search_knowledge", query: "standard shipping delivery")
      else
        evidence = request.fetch("messages").find { |message| message["role"] == "tool" }.fetch("content")
        expect(evidence).to include("3-5 business days")
        "Standard shipping normally takes 3-5 business days."
      end
    end
    expect { run_example("24_vector_store_dimension") }
      .to output(/Mismatched add rejected:.*Retrieved through 1 VectorSearch call/m).to_stdout
    expect(stub.calls.length).to eq(2)
  end

  it "completes external work through task_state and async handles" do
    expect { run_example("25_event_loop") }
      .to output(/SUMMARY:.*Completed 3 async Workflow invocations/m).to_stdout
    expect(WebMock).not_to have_requested(:any, /chat\/completions/)
  end

  context "28_filter" do
    def lookup(id)
      ExampleChatStub.tool("customer_lookup", customer_id: id)
    end

    def masked(id)
      "customer=#{id}; email=[EMAIL REDACTED]; tier=gold"
    end

    def stub_lookups(*replies)
      responses = [lookup("42"), masked("42"), *replies]
      ExampleChatStub.new { |_request, index| responses.fetch(index) }
    end

    it "blocks secret input, masks each Tool result before follow-up and masks new email in the final reply" do
      stub = stub_lookups(lookup("99"), "customer=99; email=other@example.test; tier=gold")
      expect { run_example("28_filter") }
        .to output(/Blocked:.*Filtered tool result: #{Regexp.escape(masked("42"))}.*Output: +#{Regexp.escape(masked("99"))}/m).to_stdout
      expect(stub.calls.length).to eq(4)
      messages = stub.calls.flat_map { |request| request.fetch("messages") }
      expect(messages.to_s).not_to include("TOP-SECRET")
      expect(messages.select { |m| m["role"] == "tool" }.map { |m| m["content"] })
        .to eq([masked("42"), masked("99")])
    end

    it "rejects a plausible reply without a fresh Tool call even after a successful lookup" do
      stub = stub_lookups(lookup("99"), '{"customer_id":"99"}', *Array.new(3, masked("99")))
      last_summary = "answer_chars=#{masked("99").length}, customer_lookup_results=0"
      expect {
        expect { run_example("28_filter") }.to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      }.to output(/Expected one customer_lookup result, got 0.*All 4 attempts failed.*#{last_summary}/m).to_stderr
        .and output(/Class-level Filters/).to_stdout
      expect(stub.calls.size).to eq(7)
      stub.calls.last(3).each do |request|
        expect(request.fetch("messages")).to eq(stub.calls[2].fetch("messages"))
      end
    end

    it "retries an incomplete answer and a wrong customer with independent conversations" do
      stub = stub_lookups(
        lookup("99"), "email=[EMAIL REDACTED]",
        lookup("42"), masked("99"),
        lookup("99"), masked("99")
      )
      expect { run_example("28_filter") }
        .to output(/OK \(attempt 3\).*Output: +customer=99/m).to_stdout
        .and output(/final answer did not preserve.*Tool result did not match/m).to_stderr
      expect(stub.calls.size).to eq(8)
      expect(stub.calls.values_at(2, 4, 6).map { |r| r.fetch("messages") }.uniq.size).to eq(1)
    end

    it "requires one lookup per attempt for the instance-level filter as well" do
      replies = [masked("42"), lookup("42"), lookup("42"), masked("42"),
        lookup("42"), masked("42"), lookup("99"), masked("99")]
      stub = ExampleChatStub.new { |_request, index| replies.fetch(index) }
      expect { run_example("28_filter") }
        .to output(/OK \(attempt 3\).*Filtered tool result: customer=42/m).to_stdout
        .and output(/got 0.*got 2/m).to_stderr
      expect(stub.calls.values_at(0, 1, 4).map { |r| r.fetch("messages") }.uniq.size).to eq(1)
    end
  end
end
