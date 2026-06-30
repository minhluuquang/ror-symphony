module Symphony
  module Agents
    class CodexAgent
      Result = Struct.new(
        :outcome,
        :issue,
        :attempt,
        :session_id,
        :started_at,
        :events,
        :input_tokens,
        :output_tokens,
        :error,
        keyword_init: true
      )

      def initialize(prompt_template:, client:, workspace_manager:, dynamic_tools: nil)
        @prompt_renderer = PromptRenderer.new(prompt_template)
        @client = client
        @workspace_manager = workspace_manager
        @dynamic_tools = dynamic_tools
      end

      def run(issue:, attempt:, now: Time.current)
        failed = false
        workspace = @workspace_manager.prepare(issue)
        @workspace_manager.before_run(workspace, issue: issue)
        response = @client.run_turn(
          prompt: @prompt_renderer.render(issue: issue, extras: { attempt: attempt }),
          workspace_path: workspace.path.to_s,
          initialize_params: initialize_params
        )
        @workspace_manager.after_run(workspace, issue: issue)

        Result.new(
          outcome: outcome_for(response.outcome),
          issue: issue,
          attempt: attempt,
          session_id: response.turn_id || response.thread_id || response.session_id,
          started_at: now,
          events: response.events.map { |event| event_for(issue, response, event, now) },
          input_tokens: response.input_tokens.to_i,
          output_tokens: response.output_tokens.to_i,
          error: error_for(response.outcome)
        )
      rescue PromptRenderer::Error, WorkspaceManager::Error, HookRunner::Error, CodexAppServerClient::Error => e
        failed = true
        Result.new(
          outcome: "blocked",
          issue: issue,
          attempt: attempt,
          session_id: "#{issue.identifier.downcase}-blocked-#{attempt}",
          started_at: now,
          events: [ blocked_event(issue, e, attempt, now) ],
          input_tokens: 0,
          output_tokens: 0,
          error: e.message
        )
      ensure
        @workspace_manager.after_run(workspace, issue: issue) if workspace && failed
      end

      private

      def initialize_params
        return {} unless @dynamic_tools

        {
          capabilities: {
            dynamic_tools: @dynamic_tools.definitions
          }
        }
      end

      def outcome_for(outcome)
        return "success" if outcome == "success"
        return "blocked" if outcome == "blocked"

        "failure"
      end

      def error_for(outcome)
        outcome_for(outcome) == "failure" ? "Codex turn #{outcome}" : nil
      end

      def event_for(issue, response, event, now)
        {
          event_type: event[:event_type],
          issue_id: issue.id,
          issue_identifier: issue.identifier,
          session_id: response.turn_id || response.thread_id || response.session_id,
          payload: event[:payload],
          occurred_at: now
        }
      end

      def blocked_event(issue, error, attempt, now)
        {
          event_type: "codex.blocked",
          issue_id: issue.id,
          issue_identifier: issue.identifier,
          session_id: "#{issue.identifier.downcase}-blocked-#{attempt}",
          payload: { error: error.message, attempt: attempt },
          occurred_at: now
        }
      end
    end
  end
end
