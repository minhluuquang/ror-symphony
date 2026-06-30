require "fileutils"

module Symphony
  class WorkspaceManager
    Error = Class.new(StandardError)

    Workspace = Struct.new(
      :path,
      :name,
      :created,
      :reused,
      keyword_init: true
    )

    def initialize(root:, hooks: {}, hook_timeout_ms: 30_000, reuse: true, hook_runner: nil)
      @root = Pathname(root).expand_path
      @reuse = reuse
      @hook_runner = hook_runner || HookRunner.new(hooks: hooks, timeout_ms: hook_timeout_ms)
    end

    def prepare(issue)
      ensure_root!

      path = path_for(issue)
      existed = path.exist?
      validate_workspace_path!(path)

      if existed
        raise Error, "workspace path is not a directory: #{path}" unless path.directory?
        raise Error, "workspace already exists: #{path}" unless @reuse
      else
        FileUtils.mkdir_p(path)
      end

      workspace = Workspace.new(
        path: path,
        name: path.basename.to_s,
        created: !existed,
        reused: existed
      )
      run_hook(:after_create, workspace, issue) if workspace.created
      workspace
    end

    def before_run(workspace, issue:)
      run_hook(:before_run, workspace, issue)
    end

    def after_run(workspace, issue:)
      run_hook(:after_run, workspace, issue)
    end

    def cleanup(workspace_or_issue, issue: nil)
      workspace = workspace_or_issue.is_a?(Workspace) ? workspace_or_issue : workspace_for(workspace_or_issue)
      issue ||= workspace_or_issue unless workspace_or_issue.is_a?(Workspace)

      return workspace unless workspace.path.exist?

      validate_workspace_path!(workspace.path)
      run_hook(:before_remove, workspace, issue) if issue
      FileUtils.rm_rf(workspace.path)
      workspace
    end

    def workspace_for(issue)
      Workspace.new(path: path_for(issue), name: PathSafety.sanitize_identifier(issue.identifier), created: false, reused: false)
    end

    def with_workspace(issue)
      workspace = prepare(issue)
      before_run(workspace, issue: issue)
      yield workspace
    ensure
      after_run(workspace, issue: issue) if workspace
    end

    private

    def ensure_root!
      raise Error, "workspace root is a symlink: #{@root}" if @root.symlink?
      raise Error, "workspace root is not a directory: #{@root}" if @root.exist? && !@root.directory?

      FileUtils.mkdir_p(@root)
    end

    def path_for(issue)
      PathSafety.workspace_path(root: @root, identifier: issue.identifier)
    rescue PathSafety::Error => e
      raise Error, e.message
    end

    def validate_workspace_path!(path)
      PathSafety.assert_inside_root!(root: @root, path: path)
    rescue PathSafety::Error => e
      raise Error, e.message
    end

    def run_hook(name, workspace, issue)
      @hook_runner.run(name, workspace_path: workspace.path, issue: issue)
    rescue HookRunner::Error => e
      raise Error, e.message
    end
  end
end
