#!/usr/bin/env python3
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
failures: list[str] = []


def fail(path: Path, message: str) -> None:
    failures.append(f"{path.relative_to(ROOT)}: {message}")


def ruby_files():
    for path in ROOT.rglob("*.rb"):
        if ".git" not in path.parts and "vendor" not in path.parts:
            yield path


for path in ruby_files():
    text = path.read_text(encoding="utf-8")
    if re.search(r"Phronomy::Task\b", text):
        fail(path, "removed Phronomy::Task name remains; use Phronomy::AsyncResult")
    if re.search(r"Phronomy::(?:TaskResult|Blocking|Runnable)\b|Phronomy::Execution\.run(?:_async)?\b", text):
        fail(path, "removed execution API remains, use Invocation and AsyncResult")
    if re.search(r"\bfan_out(?:_async)?\s*\(", text):
        fail(path, "removed fan_out API remains; use Invocation.compose_async or dispatch_parallel")
    if "Phronomy::Agent::Context::Capability::Base" in text:
        fail(path, "legacy Capability::Base spelling remains; use Phronomy::Tool::Base")
    for removed in ["Phronomy::Agent::Context::Instruction::PromptTemplate", "Phronomy::Agent::LLMInputPatch", "Phronomy::Agent::ContextPolicy", "Phronomy::Agent::Selection"]:
        if removed in text:
            fail(path, f"removed Context API remains: {removed}")
    for removed in ["Phronomy::VectorStore::Embeddings", "Phronomy::VectorStore::Loader", "Phronomy::VectorStore::Splitter"]:
        if removed in text:
            fail(path, f"removed unit5 namespace remains: {removed}")
    if re.search(r"Phronomy::(?:TokenUsage|TransportError|RateLimitError|AuthenticationError|ContextLengthError)\b", text):
        fail(path, "removed root LLM value/failure name remains; use Phronomy::LLMAdapter")
    if "Phronomy::Agent::Runner" in text:
        fail(path, "removed Agent::Runner namespace remains")
    for removed in ["Phronomy::Agent::SharedState", "Phronomy::Agent::HandoffRunner", "Phronomy::MultiAgent::Runner"]:
        if re.search(rf"{re.escape(removed)}\b", text):
            fail(path, f"removed coordination API remains: {removed}")
    if re.search(r"class\s+\w+\s*<\s*Phronomy::MultiAgent::TeamCoordinator", text):
        if not re.search(r"^\s*team_definition\s+id:", text, re.M):
            fail(path, "TeamCoordinator subclass is missing a durable team_definition")
    if ".thread_id" in text:
        fail(path, "removed WorkflowContext#thread_id accessor remains")
    if re.search(r"\.signal\(\s*thread_id\s*:", text, re.S):
        fail(path, "Workflow#signal(thread_id:) remains")
    if re.search(r"\.set_graph_metadata\(\s*thread_id\s*:", text, re.S):
        fail(path, "set_graph_metadata(thread_id:) remains")
    if re.search(r"config\s*:\s*\{[^}]*\bthread_id\s*:", text, re.S):
        fail(path, "Workflow config thread_id remains")
    if re.search(r"config\s*:\s*\{[^}]*\bsession_id\s*:", text, re.S):
        fail(path, "generic Agent session_id config remains")
    if "on_tool_approval_required" in text:
        fail(path, "removed approval listener API remains")
    if any(part in path.parts for part in ["30_sqlite_persistence", "31_postgresql_persistence"]):
        if "::TransactionView.new(" in text:
            fail(path, "SQL TransactionView must be created with .build(connection_pool:, connection:)")


    # Helper methods that bridge async completion back into Workflow#signal must
    # use the canonical workflow_instance_id keyword as well. This catches
    # mechanical rename bugs that are valid Ruby syntax but fail at callback time.
    if re.search(
        r"\b(?:signal_completion|signal_node_result)\s*\([^)]*\bthread_id\s*:", text, re.S
    ):
        fail(path, "Workflow completion helper still uses thread_id keyword")

    # High-signal per-operation listener patterns.
    # 21_team_coordinator uses TeamCoordinator#stream(&block) — a coordinator-specific
    # task-progress callback, not the Agent on_event SPI; skip the block check there.
    is_team_coordinator = "21_team_coordinator" in path.parts
    if re.search(
        r"\.(?:invoke|invoke_async|stream|stream_async)\s*\([^)]*\bon_event\s*:",
        text,
        re.S,
    ):
        fail(path, "per-operation on_event listener remains")
    if not is_team_coordinator and re.search(
        r"\.(?:invoke|invoke_async|stream|stream_async)\s*\([^)]*\)\s+do\s*\|event\|",
        text,
        re.S,
    ):
        fail(path, "per-operation event block remains")

for path in (ROOT / "packages/phronomy-active_record/lib/phronomy/active_record/storage").glob("*.rb"):
    text = path.read_text(encoding="utf-8")
    for stale in ["Phronomy::Agent", "Phronomy::MultiAgent", "Phronomy::Workflow", "Phronomy::ContentStore",
                  "assert_agent_watermark", "phronomy_agents", "phronomy_executions", "phronomy_teams"]:
        if stale in text:
            fail(path, f"domain dependency in neutral SQL driver: {stale}")
for root_name, dialect in [("30_sqlite_persistence", "sqlite"), ("31_postgresql_persistence", "postgresql")]:
    path = ROOT / root_name / "lib" / f"active_record_{dialect}_persistence.rb"
    text = path.read_text(encoding="utf-8")
    if "< PhronomyActiveRecord::Storage::Backend" not in text or not any(
        marker in text for marker in ("StorageMapping.resources", "StorageMapping.options(")
    ):
        fail(path, "SPI 2 resource composition missing")

if failures:
    print("Current Phronomy API preflight FAILED", file=sys.stderr)
    for item in failures:
        print(f"  - {item}", file=sys.stderr)
    raise SystemExit(1)

print("Current Phronomy API preflight PASS")
