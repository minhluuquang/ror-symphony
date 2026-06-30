module Symphony
  class IssueSelector
    def initialize(active_states:, terminal_states:, required_labels: [], state_concurrency_limits: {})
      @active_states = active_states
      @terminal_states = terminal_states
      @required_labels = required_labels
      @state_concurrency_limits = state_concurrency_limits.to_h.stringify_keys
    end

    def select(candidates:, runtime_state:, capacity:)
      return [] if capacity.to_i <= 0

      selected = []
      selected_counts = Hash.new(0)

      candidates
        .select { |issue| eligible?(issue, runtime_state) }
        .sort_by { |issue| [ issue.priority.to_i, issue.created_at || Time.at(0), issue.identifier.to_s ] }
        .each do |issue|
          next unless state_slot_available?(issue, runtime_state, selected_counts)

          selected << issue
          selected_counts[issue.state] += 1
          break if selected.size >= capacity
        end

      selected
    end

    private

    def eligible?(issue, runtime_state)
      issue.id.present? &&
        issue.identifier.present? &&
        issue.title.present? &&
        @active_states.include?(issue.state) &&
        !@terminal_states.include?(issue.state) &&
        required_labels_present?(issue) &&
        blockers_terminal?(issue) &&
        runtime_state.dispatchable?(issue.id)
    end

    def required_labels_present?(issue)
      @required_labels.all? { |label| issue.labels.include?(label) }
    end

    def blockers_terminal?(issue)
      Array(issue.blockers).all? do |blocker|
        state = blocker["state"] || blocker[:state]
        state.present? && @terminal_states.include?(state)
      end
    end

    def state_slot_available?(issue, runtime_state, selected_counts)
      limit = @state_concurrency_limits[issue.state]
      return true if limit.blank?

      runtime_state.running_count_for_state(issue.state) + selected_counts[issue.state] < limit.to_i
    end
  end
end
