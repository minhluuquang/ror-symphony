class CreateSymphonyTables < ActiveRecord::Migration[8.1]
  def change
    create_table :orchestrator_runs do |t|
      t.string :status, null: false
      t.datetime :started_at, null: false
      t.datetime :stopped_at
      t.datetime :last_heartbeat_at
      t.jsonb :config_snapshot, null: false, default: {}
      t.integer :process_id
      t.string :hostname
      t.text :error

      t.timestamps
    end

    add_index :orchestrator_runs, :status
    add_index :orchestrator_runs, :last_heartbeat_at
    add_index :orchestrator_runs, :started_at

    create_table :orchestrator_commands do |t|
      t.string :command_type, null: false
      t.string :status, null: false
      t.jsonb :payload, null: false, default: {}
      t.datetime :requested_at, null: false
      t.datetime :started_at
      t.datetime :completed_at
      t.datetime :expired_at
      t.references :orchestrator_run, foreign_key: true
      t.text :error

      t.timestamps
    end

    add_index :orchestrator_commands, [ :status, :requested_at ]
    add_index :orchestrator_commands, [ :command_type, :status ]

    create_table :issue_mirrors do |t|
      t.string :issue_id, null: false
      t.string :identifier, null: false
      t.string :title, null: false
      t.string :state, null: false
      t.string :runtime_status, null: false
      t.string :workspace_path
      t.jsonb :tracker_payload, null: false, default: {}
      t.jsonb :runtime_payload, null: false, default: {}
      t.datetime :last_seen_at
      t.datetime :last_transition_at

      t.timestamps
    end

    add_index :issue_mirrors, :issue_id, unique: true
    add_index :issue_mirrors, :identifier, unique: true
    add_index :issue_mirrors, :runtime_status

    create_table :session_mirrors do |t|
      t.string :session_id, null: false
      t.string :issue_id, null: false
      t.string :issue_identifier, null: false
      t.string :status, null: false
      t.integer :attempt, null: false, default: 1
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.integer :total_tokens, null: false, default: 0
      t.datetime :started_at
      t.datetime :ended_at
      t.jsonb :last_event, null: false, default: {}
      t.text :error

      t.timestamps
    end

    add_index :session_mirrors, :session_id, unique: true
    add_index :session_mirrors, [ :issue_id, :status ]

    create_table :orchestrator_events do |t|
      t.references :orchestrator_run, foreign_key: true
      t.string :issue_id
      t.string :issue_identifier
      t.string :session_id
      t.references :orchestrator_command, foreign_key: true
      t.string :event_type, null: false
      t.jsonb :payload, null: false, default: {}
      t.datetime :occurred_at, null: false

      t.timestamps
    end

    add_index :orchestrator_events, :occurred_at
    add_index :orchestrator_events, :issue_id
    add_index :orchestrator_events, :event_type
  end
end
