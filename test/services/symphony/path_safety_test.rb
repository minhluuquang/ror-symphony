require "test_helper"
require "fileutils"
require "tmpdir"

class Symphony::PathSafetyTest < ActiveSupport::TestCase
  test "sanitizes issue identifiers into workspace names under the root" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir).join("workspaces")

      path = Symphony::PathSafety.workspace_path(root: root, identifier: "../../SYM 1!")

      assert_equal root.expand_path.join("sym-1"), path
      assert path.to_s.start_with?(root.expand_path.to_s)
    end
  end

  test "rejects symlink escapes" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir).join("workspaces")
      outside = Pathname(dir).join("outside")
      FileUtils.mkdir_p(root)
      FileUtils.mkdir_p(outside)
      File.symlink(outside, root.join("sym-1"))

      error = assert_raises(Symphony::PathSafety::Error) do
        Symphony::PathSafety.assert_inside_root!(root: root, path: root.join("sym-1"))
      end

      assert_match "escapes workspace root", error.message
    end
  end
end
