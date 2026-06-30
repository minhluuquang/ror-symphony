require "test_helper"
require "tempfile"
require "tmpdir"

class Symphony::WorkflowLoaderTest < ActiveSupport::TestCase
  test "loads YAML front matter and prompt body" do
    with_workflow("---\ntracker:\n  kind: linear\n---\nPrompt body\n") do |path|
      workflow = Symphony::WorkflowLoader.new(path: path).load

      assert_equal "linear", workflow.raw_config.dig("tracker", "kind")
      assert_equal "Prompt body\n", workflow.prompt_template
    end
  end

  test "raises for invalid YAML" do
    with_workflow("---\ntracker: [\n---\nPrompt\n") do |path|
      error = assert_raises(Symphony::WorkflowLoader::Error) do
        Symphony::WorkflowLoader.new(path: path).load
      end

      assert_match "invalid workflow YAML", error.message
    end
  end

  test "raises for missing front matter" do
    with_workflow("Prompt only\n") do |path|
      error = assert_raises(Symphony::WorkflowLoader::Error) do
        Symphony::WorkflowLoader.new(path: path).load
      end

      assert_match "YAML front matter", error.message
    end
  end

  test "loads uppercase workflow path when no explicit path is given" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      root.join("WORKFLOW.md").write("---\nname: upper\n---\nupper\n")

      workflow = Symphony::WorkflowLoader.new(root: root).load

      assert_equal root.join("WORKFLOW.md"), workflow.path
      assert_equal "upper", workflow.raw_config["name"]
    end
  end

  test "raises when uppercase workflow path is missing" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)

      error = assert_raises(Symphony::WorkflowLoader::Error) do
        Symphony::WorkflowLoader.new(root: root).load
      end

      assert_match "WORKFLOW.md", error.message
    end
  end

  private

  def with_workflow(content)
    Tempfile.create("WORKFLOW.md") do |file|
      file.write(content)
      file.flush
      yield file.path
    end
  end
end
