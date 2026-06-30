require "tempfile"

module Symphony
  class HookRunner
    Error = Class.new(StandardError)
    TimeoutError = Class.new(Error)

    Result = Struct.new(
      :name,
      :command,
      :status,
      :stdout,
      :stderr,
      :duration_ms,
      keyword_init: true
    )

    def initialize(hooks:, timeout_ms:, env: {})
      @hooks = hooks.transform_keys(&:to_s)
      @timeout_ms = Integer(timeout_ms)
      @env = env.transform_keys(&:to_s)
    end

    def run(name, workspace_path:, issue:, extra_env: {})
      hook_name = name.to_s
      commands = Array(@hooks.fetch(hook_name, []))

      commands.map do |command|
        run_command(
          hook_name,
          command,
          workspace_path: Pathname(workspace_path),
          issue: issue,
          extra_env: extra_env
        )
      end
    end

    private

    def run_command(name, command, workspace_path:, issue:, extra_env:)
      started_at = monotonic_time
      stdout_file = Tempfile.new("symphony-hook-stdout")
      stderr_file = Tempfile.new("symphony-hook-stderr")
      pid = spawn_command(command, workspace_path, stdout_file, stderr_file, issue, name, extra_env)
      status = wait_for(pid, command)

      Result.new(
        name: name,
        command: command,
        status: status.exitstatus,
        stdout: read_tempfile(stdout_file),
        stderr: read_tempfile(stderr_file),
        duration_ms: ((monotonic_time - started_at) * 1000).round
      ).tap do |result|
        raise Error, "hook #{name} failed with status #{result.status}: #{result.stderr}" unless status.success?
      end
    ensure
      stdout_file&.close!
      stderr_file&.close!
    end

    def spawn_command(command, workspace_path, stdout_file, stderr_file, issue, name, extra_env)
      env = @env.merge(hook_env(issue, workspace_path, name)).merge(extra_env.transform_keys(&:to_s))
      options = { chdir: workspace_path.to_s, out: stdout_file.path, err: stderr_file.path }

      if command.is_a?(Array)
        Process.spawn(env, *command.map(&:to_s), options)
      else
        Process.spawn(env, command.to_s, options)
      end
    end

    def wait_for(pid, command)
      deadline = monotonic_time + @timeout_ms / 1000.0

      loop do
        result = Process.waitpid2(pid, Process::WNOHANG)
        return result.last if result

        if monotonic_time >= deadline
          terminate(pid)
          raise TimeoutError, "hook timed out after #{@timeout_ms}ms: #{command.inspect}"
        end

        sleep 0.01
      end
    end

    def terminate(pid)
      Process.kill("TERM", pid)
      deadline = monotonic_time + 1

      loop do
        result = Process.waitpid2(pid, Process::WNOHANG)
        return result if result
        break if monotonic_time >= deadline

        sleep 0.01
      end

      Process.kill("KILL", pid)
      Process.waitpid2(pid)
    rescue Errno::ECHILD, Errno::ESRCH
      nil
    end

    def hook_env(issue, workspace_path, name)
      {
        "SYMPHONY_HOOK" => name,
        "SYMPHONY_WORKSPACE_PATH" => workspace_path.to_s,
        "SYMPHONY_ISSUE_ID" => issue_value(issue, :id),
        "SYMPHONY_ISSUE_IDENTIFIER" => issue_value(issue, :identifier),
        "SYMPHONY_ISSUE_TITLE" => issue_value(issue, :title)
      }
    end

    def issue_value(issue, key)
      if issue.respond_to?(key)
        issue.public_send(key).to_s
      else
        issue.to_h.fetch(key.to_s, issue.to_h.fetch(key, "")).to_s
      end
    end

    def read_tempfile(file)
      file.rewind
      file.read
    end

    def monotonic_time
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
