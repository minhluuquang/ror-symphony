require "test_helper"

class Symphony::Trackers::LinearTrackerTest < ActiveSupport::TestCase
  class StubClient
    attr_reader :calls

    def initialize(*responses)
      @responses = responses
      @calls = []
    end

    def query(query, variables:, operation_name:)
      @calls << {
        query: query,
        variables: variables,
        operation_name: operation_name
      }
      @responses.shift
    end
  end

  class RaisingClient
    def query(_query, variables:, operation_name:)
      raise LinearClient::GraphQLError.new(errors: [ { "message" => "Linear failed" } ])
    end
  end

  test "fetches paginated candidates and normalizes issues" do
    client = StubClient.new(
      page(
        [
          issue_payload(
            id: "issue-1",
            identifier: "SYM-1",
            labels: [ "v1", "codex" ],
            assignee_email: "agent@example.com",
            relation_type: "blocked_by"
          )
        ],
        has_next: true,
        cursor: "cursor-1"
      ),
      page(
        [
          issue_payload(
            id: "issue-2",
            identifier: "SYM-2",
            labels: [ "v1", "codex" ],
            assignee_email: "someone@example.com"
          )
        ],
        has_next: false
      )
    )
    tracker = Symphony::Trackers::LinearTracker.new(
      client: client,
      project_slug: "symphony",
      active_states: [ "Todo", "In Progress" ],
      required_labels: [ "v1", "codex" ],
      assignee_email: "agent@example.com",
      page_size: 1
    )

    issues = tracker.candidates

    assert_equal 2, client.calls.size
    assert_equal "SymphonyLinearIssues", client.calls.first.fetch(:operation_name)
    assert_equal(
      {
        "project" => { "slugId" => { "eq" => "symphony" } },
        "state" => { "name" => { "in" => [ "Todo", "In Progress" ] } }
      },
      client.calls.first.dig(:variables, "filter")
    )
    assert_equal 1, client.calls.first.dig(:variables, "first")
    assert_nil client.calls.first.dig(:variables, "after")
    assert_equal "cursor-1", client.calls.second.dig(:variables, "after")

    assert_equal [ "SYM-1" ], issues.map(&:identifier)
    issue = issues.first
    assert_equal "issue-1", issue.id
    assert_equal "Todo", issue.state
    assert_equal "unstarted", issue.state_type
    assert_equal [ "v1", "codex" ], issue.labels
    assert_equal 2, issue.priority
    assert_equal Time.parse("2026-06-23T00:00:00Z"), issue.created_at
    assert_equal Time.parse("2026-06-23T01:00:00Z"), issue.updated_at
    assert_equal "https://linear.app/acme/issue/SYM-1/test", issue.url
    assert_equal "leo/sym-1-test", issue.branch_name
    assert_equal({ "id" => "user-1", "name" => "Agent", "display_name" => "Agent One", "email" => "agent@example.com" }, issue.assignee)
    assert_equal({ "id" => "project-1", "name" => "Symphony", "slug" => "symphony" }, issue.project)
    assert_equal [ "SYM-0" ], issue.blockers.map { |blocker| blocker.fetch("identifier") }
    assert_equal "Done", issue.blockers.first.fetch("state")
  end

  test "uses assignee id in the Linear filter when provided" do
    client = StubClient.new(page([ issue_payload ], has_next: false))
    tracker = Symphony::Trackers::LinearTracker.new(
      client: client,
      project_slug: "symphony",
      active_states: [ "Todo" ],
      assignee_id: "user-1"
    )

    tracker.candidates

    assert_equal({ "id" => { "eq" => "user-1" } }, client.calls.first.dig(:variables, "filter", "assignee"))
  end

  test "assignee name routing matches display name" do
    client = StubClient.new(page([ issue_payload ], has_next: false))
    tracker = Symphony::Trackers::LinearTracker.new(
      client: client,
      project_slug: "symphony",
      active_states: [ "Todo" ],
      assignee_name: "Agent One"
    )

    assert_equal [ "SYM-1" ], tracker.candidates.map(&:identifier)
  end

  test "states by ids fetches requested ids without route filtering" do
    client = StubClient.new(page([ issue_payload(id: "issue-3", identifier: "SYM-3", labels: []) ], has_next: false))
    tracker = Symphony::Trackers::LinearTracker.new(
      client: client,
      project_slug: "symphony",
      active_states: [ "Todo" ],
      required_labels: [ "v1" ]
    )

    assert_equal({ "issue-3" => "Todo" }, tracker.states_by_ids([ "issue-3" ]))
    assert_equal({ "in" => [ "issue-3" ] }, client.calls.first.dig(:variables, "filter", "id"))
  end

  test "terminal issues use the supplied terminal states" do
    client = StubClient.new(page([ issue_payload(state: "Done", labels: [ "v1" ]) ], has_next: false))
    tracker = Symphony::Trackers::LinearTracker.new(
      client: client,
      project_slug: "symphony",
      active_states: [ "Todo" ],
      required_labels: [ "v1" ]
    )

    issues = tracker.terminal_issues(terminal_states: [ "Done", "Closed" ])

    assert_equal [ "SYM-1" ], issues.map(&:identifier)
    assert_equal({ "name" => { "in" => [ "Done", "Closed" ] } }, client.calls.first.dig(:variables, "filter", "state"))
  end

  test "raises for malformed payloads and missing cursors" do
    bad_nodes = StubClient.new({ "issues" => { "nodes" => {}, "pageInfo" => { "hasNextPage" => false } } })
    tracker = Symphony::Trackers::LinearTracker.new(client: bad_nodes, project_slug: "symphony", active_states: [ "Todo" ])

    assert_raises(Symphony::Trackers::LinearTracker::Error) do
      tracker.candidates
    end

    missing_cursor = StubClient.new(page([ issue_payload ], has_next: true, cursor: nil))
    tracker = Symphony::Trackers::LinearTracker.new(client: missing_cursor, project_slug: "symphony", active_states: [ "Todo" ])

    assert_raises(Symphony::Trackers::LinearTracker::Error) do
      tracker.candidates
    end
  end

  test "lets structured graphql errors bubble from the client" do
    tracker = Symphony::Trackers::LinearTracker.new(client: RaisingClient.new, project_slug: "symphony", active_states: [ "Todo" ])

    error = assert_raises(LinearClient::GraphQLError) do
      tracker.candidates
    end
    assert_equal "Linear failed", error.message
  end

  private

  def page(nodes, has_next:, cursor: nil)
    {
      "issues" => {
        "nodes" => nodes,
        "pageInfo" => {
          "hasNextPage" => has_next,
          "endCursor" => cursor
        }
      }
    }
  end

  def issue_payload(id: "issue-1", identifier: "SYM-1", state: "Todo", labels: [ "v1" ], assignee_email: "agent@example.com", relation_type: nil)
    {
      "id" => id,
      "identifier" => identifier,
      "title" => "Test issue",
      "description" => "Implement this",
      "priority" => 2,
      "url" => "https://linear.app/acme/issue/#{identifier}/test",
      "branchName" => "leo/#{identifier.downcase}-test",
      "createdAt" => "2026-06-23T00:00:00Z",
      "updatedAt" => "2026-06-23T01:00:00Z",
      "state" => {
        "id" => "state-1",
        "name" => state,
        "type" => "unstarted"
      },
      "labels" => {
        "nodes" => labels.map { |label| { "id" => "label-#{label}", "name" => label } }
      },
      "assignee" => {
        "id" => "user-1",
        "name" => "Agent",
        "displayName" => "Agent One",
        "email" => assignee_email
      },
      "project" => {
        "id" => "project-1",
        "name" => "Symphony",
        "slugId" => "symphony"
      },
      "relations" => {
        "nodes" => Array(relation_type).map do |type|
          {
            "id" => "relation-1",
            "type" => type,
            "relatedIssue" => {
              "id" => "issue-0",
              "identifier" => "SYM-0",
              "title" => "Blocking issue",
              "url" => "https://linear.app/acme/issue/SYM-0/blocking",
              "state" => {
                "id" => "state-done",
                "name" => "Done",
                "type" => "completed"
              }
            }
          }
        end
      }
    }
  end
end
