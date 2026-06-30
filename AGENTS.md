# Agent Guidance

This project is a Rails-flavored Symphony implementation. Rails is the product
shell; the scheduler/orchestrator stays plain Ruby.

## Runtime Contract

- Runtime issue tracking is Linear only.
- Runtime agent execution is Codex app-server only.
- The active workflow file is `WORKFLOW.md`; do not add lowercase workflow
  fallback files.
- The orchestrator runs separately through `bin/symphony-orchestrator`.
- The orchestrator's in-memory runtime state is authoritative while that process
  is alive.
- Postgres mirrors orchestrator state and stores command rows from Rails.
- Rails controllers must read mirrors or enqueue commands; they must not run
  orchestration logic directly.

## Core Services

Keep orchestration code in service objects:

```text
app/services/symphony/orchestrator.rb
app/services/symphony/runtime_state.rb
app/services/symphony/poll_cycle.rb
app/services/symphony/issue_selector.rb
app/services/symphony/retry_queue.rb
app/services/symphony/command_inbox.rb
app/services/symphony/mirror_writer.rb
app/services/symphony/workflow_loader.rb
app/services/symphony/config_resolver.rb
app/services/symphony/workspace_manager.rb
app/services/symphony/hook_runner.rb
app/services/symphony/trackers/linear_tracker.rb
app/services/symphony/agents/codex_agent.rb
app/services/symphony/agents/codex_app_server_client.rb
app/services/symphony/dynamic_tools/router.rb
app/services/symphony/dynamic_tools/linear_graphql.rb
```

## Testing

Use Minitest. Do not introduce RSpec unless explicitly requested.

Prioritize tests for:

- workflow/config parsing;
- Linear payload normalization;
- Codex app-server protocol handling;
- dynamic tool routing;
- workspace path and hook safety;
- issue selection;
- retry/backoff behavior;
- command inbox claiming and completion;
- mirror writes;
- dashboard/API read behavior.

Use local test doubles for scheduler tests when needed, but do not add runtime
memory trackers or non-Codex agent fallbacks.

## Documentation

Keep these docs aligned when changing scope:

- `readme.md`
- `spec.md`
- `WORKFLOW.md`
- `plan/v1.md`
