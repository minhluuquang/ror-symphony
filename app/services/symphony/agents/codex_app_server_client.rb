require "json"
require "open3"
require "shellwords"

module Symphony
  module Agents
    class CodexAppServerClient
      DEFAULT_COMMAND = "codex app-server"
      DEFAULT_METHODS = {
        initialize: "initialize",
        start_thread: "thread/start",
        start_turn: "turn/start"
      }.freeze

      Result = Struct.new(
        :outcome,
        :session_id,
        :thread_id,
        :turn_id,
        :events,
        :input_tokens,
        :output_tokens,
        :total_tokens,
        :rate_limits,
        :error,
        keyword_init: true
      )

      class Error < StandardError; end
      class ReadTimeoutError < Error; end
      class TurnTimeoutError < Error; end
      class ProcessExitedError < Error; end

      class RpcError < Error
        attr_reader :code, :data

        def initialize(error)
          payload = error.is_a?(Hash) ? error : { "message" => error.to_s }
          @code = payload["code"]
          @data = payload["data"]

          super(payload["message"] || payload.to_s)
        end
      end

      class ProcessHandle
        attr_reader :stdin, :stdout, :stderr

        def self.launch(command)
          argv = command.is_a?(Array) ? command : Shellwords.split(command.to_s)
          raise ArgumentError, "codex app-server command is empty" if argv.empty?

          stdin, stdout, stderr, wait_thread = Open3.popen3(*argv)
          new(stdin: stdin, stdout: stdout, stderr: stderr, wait_thread: wait_thread)
        end

        def initialize(stdin:, stdout:, stderr:, wait_thread:)
          @stdin = stdin
          @stdout = stdout
          @stderr = stderr
          @wait_thread = wait_thread
        end

        def alive?
          @wait_thread.alive?
        end

        def exitstatus
          return nil if alive?

          @wait_thread.value.exitstatus
        end

        def close
          close_io(stdin)
          close_io(stdout)
          close_io(stderr)
          terminate_child if alive?
        end

        private

        def close_io(io)
          io.close unless io.closed?
        rescue IOError
          nil
        end

        def terminate_child
          Process.kill("TERM", @wait_thread.pid)
        rescue Errno::ESRCH
          nil
        end
      end

      attr_reader :command, :session_id

      def initialize(
        command: DEFAULT_COMMAND,
        process_factory: nil,
        event_parser: CodexEventParser.new,
        read_timeout: 10,
        turn_timeout: 600,
        method_names: {},
        clock: nil,
        wall_clock: nil
      )
        @command = command
        @process_factory = process_factory || ->(configured_command) { ProcessHandle.launch(configured_command) }
        @event_parser = event_parser
        @read_timeout = read_timeout
        @turn_timeout = turn_timeout
        @method_names = DEFAULT_METHODS.merge(method_names)
        @clock = clock || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        @wall_clock = wall_clock || -> { Time.current }
        @next_id = 1
        @pending_responses = {}
        @event_buffer = []
        @initialized = false
      end

      def start
        @process ||= @process_factory.call(command)
        self
      end

      def close
        @process&.close if @process.respond_to?(:close)
      ensure
        @process = nil
        @initialized = false
      end

      def initialize_session(params: {})
        start
        response = rpc_call(method_name(:initialize), params: default_initialize_params.merge(params))
        @session_id = identifier_from(response, "session_id", "id") || nested_identifier_from(response, "session")
        @initialized = true
        response
      end

      def start_thread(workspace_path: nil, params: {})
        initialize_session unless @initialized

        response = rpc_call(
          method_name(:start_thread),
          params: {
            session_id: session_id,
            workspace_path: workspace_path
          }.compact.merge(params)
        )
        identifier_from(response, "thread_id", "id") || nested_identifier_from(response, "thread")
      end

      def start_turn(thread_id:, prompt:, workspace_path: nil, params: {})
        initialize_session unless @initialized

        response = rpc_call(
          method_name(:start_turn),
          params: {
            session_id: session_id,
            thread_id: thread_id,
            workspace_path: workspace_path,
            prompt: prompt
          }.compact.merge(params)
        )

        turn_id = identifier_from(response, "turn_id", "id") || nested_identifier_from(response, "turn")
        stream_turn(thread_id: thread_id, turn_id: turn_id)
      end

      def run_turn(prompt:, workspace_path: nil, thread_id: nil, initialize_params: {}, thread_params: {}, turn_params: {})
        initialize_session(params: initialize_params) unless @initialized
        thread_id ||= start_thread(workspace_path: workspace_path, params: thread_params)
        start_turn(thread_id: thread_id, prompt: prompt, workspace_path: workspace_path, params: turn_params)
      end

      private

      def default_initialize_params
        {
          client: {
            name: "ror-symphony",
            version: "v1-foundation"
          },
          capabilities: {
            dynamic_tools: []
          }
        }
      end

      def method_name(name)
        @method_names.fetch(name)
      end

      def rpc_call(method, params:)
        id = @next_id
        @next_id += 1
        write_json(jsonrpc: "2.0", id: id, method: method, params: params)
        return response_result(@pending_responses.delete(id)) if @pending_responses.key?(id)

        loop do
          parsed = read_parse_result(timeout: @read_timeout)

          case parsed.kind
          when :response
            response_id = parsed.message["id"]
            return response_result(parsed.message) if response_id == id

            @pending_responses[response_id] = parsed.message
          when :notification, :malformed
            @event_buffer << parsed.event
          end
        end
      end

      def stream_turn(thread_id:, turn_id:)
        events = []
        token_accountant = TokenAccountant.new
        rate_limit_tracker = RateLimitTracker.new
        deadline = @clock.call + @turn_timeout

        if (result = consume_buffered_events(events, token_accountant, rate_limit_tracker, thread_id, turn_id))
          return result
        end

        loop do
          remaining = deadline - @clock.call
          raise TurnTimeoutError, "codex turn timed out after #{@turn_timeout}s" if remaining <= 0

          parsed = read_parse_result(timeout: [ @read_timeout, remaining ].min)
          case parsed.kind
          when :response
            @pending_responses[parsed.message["id"]] = parsed.message
          when :notification, :malformed
            if (result = consume_event(parsed.event, parsed.terminal_outcome, events, token_accountant, rate_limit_tracker, thread_id, turn_id))
              return result
            end
          end
        rescue ReadTimeoutError
          raise TurnTimeoutError, "codex turn timed out after #{@turn_timeout}s" if @clock.call >= deadline

          raise
        end
      end

      def consume_buffered_events(events, token_accountant, rate_limit_tracker, thread_id, turn_id)
        until @event_buffer.empty?
          event = @event_buffer.shift
          terminal_outcome = @event_parser.terminal_outcome_for(event)
          result = consume_event(event, terminal_outcome, events, token_accountant, rate_limit_tracker, thread_id, turn_id)
          return result if result
        end

        nil
      end

      def consume_event(event, terminal_outcome, events, token_accountant, rate_limit_tracker, thread_id, turn_id)
        events << event
        token_accountant.record_event(event)
        rate_limit_tracker.record_event(event)
        return nil unless terminal_outcome

        summary = token_accountant.summary
        Result.new(
          outcome: terminal_outcome,
          session_id: session_id_from_event(event) || session_id,
          thread_id: thread_id_from_event(event) || thread_id,
          turn_id: turn_id_from_event(event) || turn_id,
          events: events,
          input_tokens: summary.input_tokens,
          output_tokens: summary.output_tokens,
          total_tokens: summary.total_tokens,
          rate_limits: rate_limit_tracker.to_h,
          error: terminal_error(event)
        )
      end

      def read_parse_result(timeout:)
        loop do
          parsed = @event_parser.parse_line(read_line(timeout: timeout), occurred_at: @wall_clock.call)
          return parsed unless parsed.kind == :empty
        end
      end

      def read_line(timeout:)
        stdout = @process.stdout
        readable = if stdout.respond_to?(:wait_readable)
          stdout.wait_readable(timeout)
        else
          IO.select([ stdout ], nil, nil, timeout)
        end

        unless readable
          raise ProcessExitedError, process_exit_message if process_exited?

          raise ReadTimeoutError, "no codex app-server output within #{timeout}s"
        end

        line = stdout.gets
        return line if line

        raise ProcessExitedError, process_exit_message
      end

      def write_json(payload)
        start
        @process.stdin.write("#{JSON.generate(payload)}\n")
        @process.stdin.flush if @process.stdin.respond_to?(:flush)
      rescue Errno::EPIPE, IOError => e
        raise ProcessExitedError, "codex app-server stdin closed: #{e.message}"
      end

      def response_result(message)
        raise RpcError, message["error"] if message["error"]

        message.fetch("result", {})
      end

      def process_exited?
        @process.respond_to?(:alive?) && !@process.alive?
      end

      def process_exit_message
        parts = [ "codex app-server exited" ]
        parts << "status=#{@process.exitstatus}" if @process.respond_to?(:exitstatus) && @process.exitstatus
        parts << @process.error_message if @process.respond_to?(:error_message) && @process.error_message
        parts.join(" ")
      end

      def identifier_from(response, *keys)
        return nil unless response.is_a?(Hash)

        keys.lazy.map { |key| response[key] || response[key.to_s] }.find { |value| !value.nil? }
      end

      def nested_identifier_from(response, key)
        nested = response[key] || response[key.to_s] if response.is_a?(Hash)
        return nil unless nested.is_a?(Hash)

        nested["id"] || nested[:id]
      end

      def session_id_from_event(event)
        payload_value(event, "session_id")
      end

      def thread_id_from_event(event)
        payload_value(event, "thread_id")
      end

      def turn_id_from_event(event)
        payload_value(event, "turn_id")
      end

      def payload_value(event, key)
        payload = event[:payload] || event["payload"] || {}
        return nil unless payload.is_a?(Hash)

        payload[key] || payload[key.to_sym]
      end

      def terminal_error(event)
        payload = event[:payload] || event["payload"] || {}
        error = payload["error"] || payload[:error]
        return error["message"] if error.is_a?(Hash) && error["message"]
        return error if error.is_a?(String)

        payload["message"] || payload[:message] || payload["reason"] || payload[:reason]
      end
    end
  end
end
