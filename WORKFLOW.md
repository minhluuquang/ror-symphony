---
tracker:
  kind: linear
  project_slug:
    env: LINEAR_PROJECT_SLUG
  active_states:
    - Todo
    - In Progress
    - Rework
  terminal_states:
    - Done
    - Closed
    - Cancelled
    - Canceled
    - Duplicate
  required_labels: []
polling:
  interval_ms: 5000
orchestrator:
  stale_after_ms: 15000
  command_poll_limit: 10
workspace:
  root: tmp/ror-symphony-workspaces
  reuse: true
  cleanup_on_terminal: true
agent:
  kind: codex
  max_concurrent_agents: 3
  max_turns: 5
  max_attempts: 5
  max_retry_backoff_ms: 300000
retry:
  max_queue_size: 50
limits:
  state_concurrency: {}
codex:
  command:
    - codex
    - app-server
  read_timeout_ms: 10000
  turn_timeout_ms: 600000
hooks:
  timeout_ms: 30000
  after_create: []
  before_run: []
  after_run: []
  before_remove: []
server:
  host: 127.0.0.1
  port: 3000
  public_url:
mirror:
  write_policy: poll_cycle_and_major_events
---

You are working on a tracked implementation issue.

Issue:
Identifier: {{ issue.identifier }}
Title: {{ issue.title }}
State: {{ issue.state }}
Labels: {{ issue.labels }}

Description:
{% if issue.description %}
{{ issue.description }}
{% else %}
No description provided.
{% endif %}

Execution rules:

1. Work only inside the issue workspace.
2. Keep the run autonomous unless blocked by missing required auth, permissions, tools, or secrets.
3. Record meaningful progress as structured runtime events.
4. Finish only when the issue is complete, blocked, or no longer active.
5. Use the real Codex session result as the source of truth for completion, failure, or blocked state.
