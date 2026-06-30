require "liquid"
require "date"

module Symphony
  class PromptRenderer
    Error = Class.new(StandardError)

    def initialize(template)
      @template = Liquid::Template.parse(template.to_s, error_mode: :strict)
    rescue Liquid::Error => e
      raise Error, "invalid prompt template: #{e.message}"
    end

    def render(context = {})
      @template.render!(
        normalize_context(context),
        strict_variables: true,
        strict_filters: true
      )
    rescue Liquid::Error => e
      raise Error, "prompt rendering failed: #{e.message}"
    end

    private

    def normalize_context(value)
      case value
      when Hash
        value.to_h.transform_keys(&:to_s).transform_values { |child| normalize_context(child) }
      when Array
        value.map { |child| normalize_context(child) }
      else
        if exportable_object?(value)
          normalize_context(value.to_h)
        else
          value
        end
      end
    end

    def exportable_object?(value)
      value.respond_to?(:to_h) &&
        !value.is_a?(Time) &&
        !value.is_a?(Date) &&
        !value.is_a?(Pathname)
    end
  end
end
