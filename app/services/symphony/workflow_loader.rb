require "yaml"

module Symphony
  class WorkflowLoader
    Error = Class.new(StandardError)
    Result = Struct.new(:path, :raw_config, :prompt_template, keyword_init: true)

    FILENAME = "WORKFLOW.md"

    def initialize(path: nil, root: Rails.root)
      @path = path.present? ? Pathname(path) : nil
      @root = Pathname(root)
    end

    def load
      path = @path || default_path
      raise Error, "workflow file not found: #{path}" unless path.exist?

      content = path.read
      match = content.match(/\A---[ \t]*\n(?<front_matter>.*?)\n---[ \t]*\n(?<body>.*)\z/m)
      raise Error, "workflow file must start with YAML front matter" unless match

      Result.new(
        path: path,
        raw_config: parse_front_matter(match[:front_matter]),
        prompt_template: match[:body]
      )
    end

    private

    def default_path
      @root.join(FILENAME)
    end

    def parse_front_matter(front_matter)
      YAML.safe_load(front_matter, aliases: true) || {}
    rescue Psych::SyntaxError => e
      raise Error, "invalid workflow YAML: #{e.message}"
    end
  end
end
