# ror-symphony

`ror-symphony` is a Rails-flavored implementation of the Symphony idea: a product shell for managing autonomous coding-agent work, with a plain Ruby orchestrator running as its own supervised long-lived process.

This project is intentionally not a direct port of the Elixir reference implementation. It follows the language-agnostic Symphony service contract, but uses Rails 8 for the product surface: API, dashboard, database mirror, command inbox, and operational views.

## Product Shape

- Rails 8 application as the product shell.
- Plain Ruby orchestrator inside the Rails codebase.
- Orchestrator runs separately from the web process through `bin/symphony-orchestrator`.
- In-memory orchestrator state is authoritative while the orchestrator is alive.
- Postgres mirrors runtime state for Rails API/dashboard reads.
- `/api/v1/refresh` creates an `orchestrator_commands` row.
- Runtime issue tracking uses Linear.
- Runtime agent execution uses `codex app-server`.
- Workspace hooks and dashboard observability are first-class runtime surfaces.

## Process Model

```text
bin/rails server
bin/symphony-orchestrator
```

Rails serves the product. The orchestrator owns scheduling.

## Local Setup

Local development uses mise for Ruby and Docker Compose for Postgres.

```sh
mise trust
mise install
docker compose up -d db
mise run setup
mise run test
```

Stop local infrastructure without deleting the Postgres volume:

```sh
mise run teardown
```

Destroy local infrastructure and delete the Postgres volume:

```sh
mise run destroy
```

The app reads these database defaults from `.mise.toml`:

```text
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_USER=postgres
POSTGRES_PASSWORD=postgres
```

Start the web and orchestrator processes separately:

```sh
mise run server
mise run orchestrator
```

The equivalent raw commands are:

```sh
docker compose up -d db
bundle install
bin/rails db:prepare
bin/rails test
```

Run the processes directly when your shell has activated mise:

```sh
bin/rails server
bin/symphony-orchestrator
```

## v1 Scope

v1 adds the real automation capabilities:

- `WORKFLOW.md` parsing and strict prompt rendering.
- Workspace manager with hooks and safety checks.
- Codex app-server JSON-RPC client over stdio.
- Linear GraphQL tracker adapter.
- `linear_graphql` dynamic tool for Codex sessions.
- Runtime dashboard with manual refresh and operational controls.
- Reliable logs, events, token/rate-limit accounting, retry exhaustion, and blocked-session surfaces.

## Linear And Codex Mode

`WORKFLOW.md` is configured for real Linear issues and Codex by default:

```yaml
tracker:
  kind: linear
  project_slug: your-linear-project-slug
  active_states:
    - Todo
    - In Progress
  terminal_states:
    - Done
    - Closed
  required_labels:
    - symphony
agent:
  kind: codex
codex:
  command:
    - codex
    - app-server
```

Required environment for Linear mode:

```sh
LINEAR_API_KEY=lin_...
LINEAR_PROJECT_SLUG=your-linear-project-slug
```

Optional environment:

```sh
LINEAR_GRAPHQL_URL=https://api.linear.app/graphql
```

Codex mode expects `codex app-server` to be available in the orchestrator process environment. Workspace hooks run with `SYMPHONY_HOOK`, `SYMPHONY_WORKSPACE_PATH`, `SYMPHONY_ISSUE_ID`, `SYMPHONY_ISSUE_IDENTIFIER`, and `SYMPHONY_ISSUE_TITLE`.

## Production Processes

Run the web process and orchestrator as separately supervised processes:

```text
web: bin/rails server
orchestrator: bin/symphony-orchestrator
```

Both processes need the same Rails database configuration. The orchestrator also needs any tracker, Codex, hook, and MCP credentials required by `WORKFLOW.md`.

Safety assumptions:

- The orchestrator executes issue work in per-issue workspace directories under `workspace.root`.
- Hook commands are trusted operator configuration and run on the host.
- Linear GraphQL calls require a scoped Linear API key.
- Codex app-server is treated as the worker runtime; blocked turns are mirrored instead of silently stalling.

## Main Architecture

```mermaid
flowchart TD
  Rails["Rails Web Process"] --> API["Controllers / Dashboard"]
  API --> DB["Postgres"]
  API --> Commands["orchestrator_commands"]

  Runner["bin/symphony-orchestrator"] --> Orch["Plain Ruby Orchestrator"]
  Orch --> Commands
  Orch --> Tracker["Tracker Adapter"]
  Orch --> Runtime["In-Memory Runtime State"]
  Orch --> Mirror["Mirror Writer"]
  Orch --> Agent["Agent Runner"]

  Tracker --> Linear["Linear Tracker"]

  Agent --> Codex["Codex App Server"]

  Mirror --> DB
  DB --> API
```

## Planning Docs

- [spec.md](spec.md): Rails-flavored service specification.
- [WORKFLOW.md](WORKFLOW.md): active Linear/Codex workflow contract.
- [plan/v1.md](plan/v1.md): final Codex/Linear integration plan.
