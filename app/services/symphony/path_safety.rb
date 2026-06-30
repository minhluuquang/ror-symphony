require "digest"

module Symphony
  class PathSafety
    Error = Class.new(StandardError)

    class << self
      def workspace_path(root:, identifier:)
        root_path = Pathname(root).expand_path
        candidate = root_path.join(sanitize_identifier(identifier)).expand_path
        assert_inside_root!(root: root_path, path: candidate)
        candidate
      end

      def sanitize_identifier(identifier)
        raw = identifier.to_s.strip
        raise Error, "issue identifier cannot be blank" if raw.blank?

        sanitized = raw
          .gsub(/[^A-Za-z0-9._-]+/, "-")
          .gsub(/\A[.-]+/, "")
          .gsub(/[.-]+\z/, "")
          .downcase

        sanitized.presence || "issue-#{Digest::SHA256.hexdigest(raw)[0, 12]}"
      end

      def assert_inside_root!(root:, path:)
        root_path = Pathname(root).expand_path
        path_path = Pathname(path).expand_path
        root_real = realpath_allow_missing(root_path)
        path_real = realpath_allow_missing(path_path)

        return path_path if same_or_child?(root_real, path_real)

        raise Error, "path escapes workspace root: #{path_path}"
      end

      private

      def realpath_allow_missing(path)
        missing = []
        current = path

        until current.exist?
          missing.unshift(current.basename.to_s)
          parent = current.parent
          raise Error, "cannot resolve path: #{path}" if parent == current

          current = parent
        end

        current.realpath.join(*missing)
      end

      def same_or_child?(root, path)
        root_string = root.to_s
        path_string = path.to_s

        path_string == root_string || path_string.start_with?("#{root_string}#{File::SEPARATOR}")
      end
    end
  end
end
