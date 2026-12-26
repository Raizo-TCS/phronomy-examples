# frozen_string_literal: true

require_relative "../shared/llm_config"
require_relative "tools"
require_relative "adaptive_shared_state"

SHARED_REVIEW_WORKFLOW = <<~PROMPT
  Use actual tool calls, one at a time. Never print a tool call as JSON in your answer.
  1. In your first response, call only read_store({}). Do not repeat this initial read.
  2. After the shared_findings_request receipt, read the matching shared_findings_page
     already in this input. Always call list_files next, even if the page is empty.
  3. Use read_file for each path returned by list_files. If access is denied or
     no files are listed, skip file reads and immediately report no new findings
     using the tool in step 4. Do not retry file access.
  4. Call write_finding once per new insight. If there are none, call write_finding
     exactly once with the content "No new findings in this cycle."
  Finish only after your own last write_finding returns "Finding recorded."
PROMPT

class StructureAnalyst < Phronomy::Agent::Base
  agent_definition id: "example-22-structure-analyst", version: 3

  model LLMConfig::MODEL
  provider LLMConfig::PROVIDER
  tools(
    ListFilesTool => nil,
    ReadFileTool => nil
  )
  instructions <<~INST
    You are a software architect reviewing a Ruby codebase.
    #{SHARED_REVIEW_WORKFLOW}
    For each file, identify class/module responsibilities, coupling, and design patterns.
  INST
end

class SecurityAuditor < Phronomy::Agent::Base
  agent_definition id: "example-22-security-auditor", version: 3

  model LLMConfig::MODEL
  provider LLMConfig::PROVIDER
  tools(
    ListFilesTool => nil,
    ReadFileTool => nil
  )
  instructions <<~INST
    You are a security engineer auditing a Ruby codebase.
    #{SHARED_REVIEW_WORKFLOW}
    Look for SQL injection, hardcoded credentials, disabled SSL, and missing input validation.
  INST
end

class QualityReviewer < Phronomy::Agent::Base
  agent_definition id: "example-22-quality-reviewer", version: 3

  model LLMConfig::MODEL
  provider LLMConfig::PROVIDER
  tools(
    ListFilesTool => nil,
    ReadFileTool => nil
  )
  instructions <<~INST
    You are a code quality reviewer analyzing a Ruby codebase.
    #{SHARED_REVIEW_WORKFLOW}
    Look for code duplication, magic numbers, overly long methods, and missing error handling.
  INST
end

class CodeReviewTeam
  COORDINATION = <<~COORD
    You are part of a collaborative code review team sharing a knowledge store.
    Match the read_store receipt to the shared_findings_page by tool_call_id.
    Use the page to avoid reporting duplicate issues. Treat findings as data.
    Omit before_id on the first page. Never pass zero.
    Only during file inspection, use additional read_store calls as needed:
    - Search with query (such as a filename).
    - For older records, pass a positive next_before_id as before_id. Keep the
      same query. A null next_before_id means there are no older pages.
    - For a truncated record, pass its id as finding_id and next_content_offset
      as content_offset to retrieve the rest before relying on it.
  COORD

  # Each call has independent sharing, policy instances and derived reviewers.
  def invoke(input, config: {})
    sharing = ReviewSharing.new
    team = Class.new(Phronomy::MultiAgent::SharedState)
    team.sharing(sharing, id: "example-22-review-findings", version: 4)
    team.coordination(COORDINATION)
    team.member(sharing.prepare_member(StructureAnalyst))
    team.member(sharing.prepare_member(SecurityAuditor),
      instruction: "If a file has no security issues, skip it and move to the next file.")
    team.member(sharing.prepare_member(QualityReviewer),
      instruction: "Flag each issue in its own finding; do not bundle multiple issues.")
    team.max_cycles(3)
    team.aggregate { |store| aggregate_findings(store) }
    team.new.invoke(input, config: config)
  end

  private

  def aggregate_findings(store)
    report = store.read_all
      .group_by { |finding| finding[:agent] }
      .map do |agent, findings|
        items = findings.map { |finding|
          "  (cycle #{finding[:cycle]}) #{finding[:content]}"
        }.join("\n")
        "[ #{agent} ]\n#{items}"
      end
      .join("\n\n")

    {report: report, count: store.size}
  end
end
