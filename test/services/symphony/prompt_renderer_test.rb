require "test_helper"

class Symphony::PromptRendererTest < ActiveSupport::TestCase
  test "renders liquid-compatible prompt from issue context" do
    issue = symphony_issue(
      id: "issue-1",
      identifier: "SYM-1",
      title: "Build workflow",
      labels: [ "v1" ],
      description: "Implement strict prompts"
    )

    output = Symphony::PromptRenderer.new(<<~LIQUID).render(issue: issue)
      {{ issue.identifier }}: {{ issue.title }}
      {% if issue.description %}{{ issue.description | upcase }}{% endif %}
    LIQUID

    assert_includes output, "SYM-1: Build workflow"
    assert_includes output, "IMPLEMENT STRICT PROMPTS"
  end

  test "raises for unknown variables" do
    error = assert_raises(Symphony::PromptRenderer::Error) do
      Symphony::PromptRenderer.new("{{ issue.missing }}").render(issue: { identifier: "SYM-1" })
    end

    assert_match "undefined variable", error.message
  end

  test "raises for unknown filters" do
    error = assert_raises(Symphony::PromptRenderer::Error) do
      Symphony::PromptRenderer.new("{{ issue.identifier | nope }}").render(issue: { identifier: "SYM-1" })
    end

    assert_match "undefined filter", error.message
  end
end
