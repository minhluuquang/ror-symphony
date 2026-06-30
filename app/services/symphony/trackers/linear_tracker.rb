require "time"

module Symphony
  module Trackers
    class LinearTracker
      Error = Class.new(StandardError)

      Issue = Struct.new(
        :id,
        :identifier,
        :title,
        :state,
        :state_type,
        :labels,
        :priority,
        :created_at,
        :updated_at,
        :description,
        :url,
        :branch_name,
        :blockers,
        :assignee,
        :project,
        :raw,
        keyword_init: true
      ) do
        def to_h
          {
            id: id,
            identifier: identifier,
            title: title,
            state: state,
            state_type: state_type,
            labels: labels,
            priority: priority,
            created_at: created_at&.iso8601,
            updated_at: updated_at&.iso8601,
            description: description,
            url: url,
            branch_name: branch_name,
            blockers: blockers,
            assignee: assignee,
            project: project
          }
        end
      end

      ISSUES_QUERY = <<~GRAPHQL
        query SymphonyLinearIssues($first: Int!, $after: String, $filter: IssueFilter) {
          issues(first: $first, after: $after, filter: $filter) {
            nodes {
              id
              identifier
              title
              description
              priority
              url
              branchName
              createdAt
              updatedAt
              state {
                id
                name
                type
              }
              labels {
                nodes {
                  id
                  name
                }
              }
              assignee {
                id
                name
                displayName
                email
              }
              project {
                id
                name
                slugId
              }
              relations {
                nodes {
                  id
                  type
                  relatedIssue {
                    id
                    identifier
                    title
                    url
                    state {
                      id
                      name
                      type
                    }
                  }
                  issue {
                    id
                  }
                }
              }
            }
            pageInfo {
              hasNextPage
              endCursor
            }
          }
        }
      GRAPHQL

      DEFAULT_PAGE_SIZE = 50

      def initialize(client: LinearClient.new, project_slug:, active_states:, required_labels: [], assignee: nil, assignee_id: nil, assignee_email: nil, assignee_name: nil, page_size: DEFAULT_PAGE_SIZE)
        raise Error, "project_slug is required" if project_slug.blank?

        @client = client
        @project_slug = project_slug.to_s
        @active_states = Array(active_states).map(&:to_s)
        @required_labels = Array(required_labels).map(&:to_s).reject(&:blank?)
        @assignee_route = normalize_assignee_route(
          assignee: assignee,
          assignee_id: assignee_id,
          assignee_email: assignee_email,
          assignee_name: assignee_name
        )
        @page_size = Integer(page_size)
        raise Error, "page_size must be positive" unless @page_size.positive?
      rescue ArgumentError
        raise Error, "page_size must be positive"
      end

      def candidates
        fetch_issues(state_names: @active_states, apply_routes: true)
      end

      def states_by_ids(ids)
        ids = Array(ids).map(&:to_s).reject(&:blank?)
        return {} if ids.empty?

        fetch_issues(ids: ids, apply_routes: false)
          .index_by(&:id)
          .slice(*ids)
          .transform_values(&:state)
      end

      def terminal_issues(terminal_states:)
        fetch_issues(state_names: terminal_states, apply_routes: true)
      end

      private

      def fetch_issues(state_names: nil, ids: nil, apply_routes:)
        filter = issue_filter(state_names: state_names, ids: ids)
        issues = []
        after = nil

        loop do
          data = @client.query(
            ISSUES_QUERY,
            variables: {
              "first" => @page_size,
              "after" => after,
              "filter" => filter
            },
            operation_name: "SymphonyLinearIssues"
          )
          connection = data["issues"]
          raise Error, "malformed Linear issues payload: issues connection missing" unless connection.is_a?(Hash)

          nodes = connection["nodes"]
          raise Error, "malformed Linear issues payload: nodes must be an array" unless nodes.is_a?(Array)

          issues.concat(nodes.map { |node| normalize_issue(node) })
          page_info = connection["pageInfo"] || {}
          break unless page_info["hasNextPage"]

          after = page_info["endCursor"]
          raise Error, "malformed Linear issues payload: next page cursor missing" if after.blank?
        end

        apply_routes ? issues.select { |issue| routed_issue?(issue) } : issues
      end

      def issue_filter(state_names:, ids:)
        filter = {
          "project" => {
            "slugId" => {
              "eq" => @project_slug
            }
          }
        }

        states = Array(state_names).map(&:to_s).reject(&:blank?)
        filter["state"] = { "name" => { "in" => states } } if states.any?

        issue_ids = Array(ids).map(&:to_s).reject(&:blank?)
        filter["id"] = { "in" => issue_ids } if issue_ids.any?

        if @assignee_route["id"].present?
          filter["assignee"] = { "id" => { "eq" => @assignee_route.fetch("id") } }
        end

        filter
      end

      def normalize_issue(row)
        data = row.to_h.deep_stringify_keys
        state = data["state"].to_h

        missing = []
        missing << "id" if data["id"].blank?
        missing << "identifier" if data["identifier"].blank?
        missing << "title" if data["title"].blank?
        missing << "state.name" if state["name"].blank?
        raise Error, "malformed Linear issue payload missing #{missing.join(', ')}" if missing.any?

        Issue.new(
          id: data.fetch("id").to_s,
          identifier: data.fetch("identifier").to_s,
          title: data.fetch("title").to_s,
          state: state.fetch("name").to_s,
          state_type: state["type"]&.to_s,
          labels: normalize_labels(data["labels"]),
          priority: normalize_priority(data["priority"]),
          created_at: parse_time(data["createdAt"], "createdAt"),
          updated_at: parse_time(data["updatedAt"], "updatedAt"),
          description: data["description"].to_s,
          url: data["url"]&.to_s,
          branch_name: data["branchName"]&.to_s,
          blockers: normalize_blockers(data),
          assignee: normalize_assignee(data["assignee"]),
          project: normalize_project(data["project"]),
          raw: data
        )
      end

      def normalize_labels(value)
        nodes_from(value).filter_map do |label|
          name = label.respond_to?(:[]) ? label["name"] || label[:name] : label
          name.to_s.presence
        end.uniq
      end

      def normalize_priority(value)
        priority = Integer(value || 0)
        priority.positive? ? priority : 100
      rescue ArgumentError, TypeError
        raise Error, "malformed Linear issue payload has invalid priority"
      end

      def normalize_blockers(data)
        direct_blockers = nodes_from(data["blockers"] || data["blockedBy"]).map do |issue|
          normalize_blocker(issue, relation_type: "blocked_by")
        end

        relation_blockers = nodes_from(data["relations"]).filter_map do |relation|
          relation = relation.to_h.deep_stringify_keys
          next unless blocker_relation?(relation, current_issue_id: data["id"])

          issue = relation["targetIssue"] || relation["relatedIssue"] || relation["issue"]
          normalize_blocker(issue, relation_type: relation["type"])
        end

        (direct_blockers + relation_blockers).compact.uniq { |blocker| blocker["id"] || blocker["identifier"] }
      end

      def normalize_blocker(issue, relation_type:)
        return nil unless issue.respond_to?(:to_h)

        data = issue.to_h.deep_stringify_keys
        state = data["state"].to_h

        {
          "id" => data["id"]&.to_s,
          "identifier" => data["identifier"]&.to_s,
          "title" => data["title"]&.to_s,
          "state" => state["name"]&.to_s,
          "state_type" => state["type"]&.to_s,
          "url" => data["url"]&.to_s,
          "relation_type" => relation_type&.to_s
        }.compact
      end

      def blocker_relation?(relation, current_issue_id:)
        type = relation["type"].to_s.downcase.tr("-", "_")
        return true if [ "blocked_by", "blocking_dependency" ].include?(type)
        return false unless type == "blocks"

        source_id = relation.dig("sourceIssue", "id") || relation.dig("issue", "id")
        return source_id.to_s != current_issue_id.to_s if source_id.present?

        true
      end

      def normalize_assignee(value)
        return {} unless value.respond_to?(:to_h)

        data = value.to_h.deep_stringify_keys
        {
          "id" => data["id"]&.to_s,
          "name" => data["name"]&.to_s,
          "display_name" => data["displayName"]&.to_s,
          "email" => data["email"]&.to_s
        }.compact
      end

      def normalize_project(value)
        return {} unless value.respond_to?(:to_h)

        data = value.to_h.deep_stringify_keys
        {
          "id" => data["id"]&.to_s,
          "name" => data["name"]&.to_s,
          "slug" => (data["slugId"] || data["slug"])&.to_s
        }.compact
      end

      def normalize_assignee_route(assignee:, assignee_id:, assignee_email:, assignee_name:)
        route = {}

        if assignee.respond_to?(:to_h)
          data = assignee.to_h.deep_stringify_keys
          route["id"] = data["id"]
          route["email"] = data["email"]
          route["name"] = data["name"] || data["display_name"]
        elsif assignee.present?
          route["any"] = assignee.to_s
        end

        route["id"] = assignee_id if assignee_id.present?
        route["email"] = assignee_email if assignee_email.present?
        route["name"] = assignee_name if assignee_name.present?

        route.transform_values { |value| value.to_s }.reject { |_key, value| value.blank? }
      end

      def routed_issue?(issue)
        required_labels_present?(issue) && assignee_matches?(issue)
      end

      def required_labels_present?(issue)
        @required_labels.all? { |label| issue.labels.include?(label) }
      end

      def assignee_matches?(issue)
        return true if @assignee_route.empty?

        assignee = issue.assignee || {}
        return assignee.value?(@assignee_route["any"]) if @assignee_route["any"].present?

        @assignee_route.all? do |key, value|
          if key == "name"
            [ assignee["name"], assignee["display_name"] ].include?(value)
          else
            assignee[key] == value
          end
        end
      end

      def nodes_from(value)
        if value.respond_to?(:[])
          nodes = value["nodes"] || value[:nodes]
          return Array(nodes) if nodes
        end

        Array(value)
      end

      def parse_time(value, field)
        return nil if value.blank?

        value.respond_to?(:to_time) ? value.to_time : Time.parse(value.to_s)
      rescue ArgumentError
        raise Error, "malformed Linear issue payload has invalid #{field}"
      end
    end
  end
end
