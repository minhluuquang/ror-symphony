# ror-symphony Service Specification

Status: Linear/Codex runtime

Purpose: define a Rails 8 product shell and plain Ruby orchestrator that run
autonomous implementation work from Linear through Codex app-server.

## Runtime Processes

```text
bin/rails server
bin/symphony-orchestrator
```

The Rails process:

- serves JSON API and dashboard pages;
- writes command rows such as refresh requests;
- reads mirrored orchestrator state from Postgres.

The orchestrator process:

- loads `WORKFLOW.md`;
- resolves Linear, Codex, workspace, hook, retry, and server settings;
- polls Linear candidates;
- owns in-memory runtime state;
- dispatches Codex turns in per-issue workspaces;
- processes command rows;
- writes issue/session/event mirrors;
- updates heartbeat.

## Workflow Contract

`WORKFLOW.md` is required. It contains YAML front matter plus a Liquid-compatible
prompt body.

Required runtime choices:

```yaml
tracker:
  kind: linear
agent:
  kind: codex
```

The resolver rejects missing Linear project slug, unknown tracker kinds, unknown
agent kinds, invalid hook definitions, and invalid numeric settings.

## Tracker

The Linear tracker:

- fetches candidates by project slug and active states;
- fetches tracked issue states by ID for reconciliation;
- fetches terminal issues when needed by the orchestrator;
- normalizes labels, blockers, priority, state, URL, branch name, timestamps,
  assignee, and project payloads;
- supports required-label and assignee routing.

## Agent Runner

The Codex agent runner:

- creates or reuses a sanitized issue workspace;
- runs lifecycle hooks;
- renders the strict workflow prompt;
- starts a Codex app-server session/thread/turn over JSON-RPC stdio;
- streams normalized events until success, failure, cancellation, or blocked;
- records token and rate-limit events;
- mirrors blocked sessions instead of silently stalling.

## Dynamic Tools

The dynamic tool router advertises and executes `linear_graphql`.

`linear_graphql` accepts exactly one GraphQL operation and returns structured
success or failure output. Unsupported tools fail quickly.

## Rails Surfaces

Required endpoints:

- `GET /api/v1/state`
- `GET /api/v1/issues/:identifier`
- `POST /api/v1/refresh`

The dashboard shows:

- orchestrator health and staleness;
- mirrored issues and sessions;
- blocked sessions;
- retry queue;
- token totals;
- latest rate-limit snapshot;
- recent errors/events;
- recent commands;
- manual refresh.

## Data Ownership

The orchestrator process owns live scheduling state. Postgres is a mirror plus
command inbox; mirror rows are for Rails reads and operator visibility.

## Local Runtime Requirements

- mise-managed Ruby;
- Docker Compose Postgres;
- `LINEAR_API_KEY`;
- `LINEAR_PROJECT_SLUG`;
- authenticated `codex app-server` command in the orchestrator environment.
