# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_06_23_143500) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "issue_mirrors", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "identifier", null: false
    t.string "issue_id", null: false
    t.datetime "last_seen_at"
    t.datetime "last_transition_at"
    t.jsonb "runtime_payload", default: {}, null: false
    t.string "runtime_status", null: false
    t.string "state", null: false
    t.string "title", null: false
    t.jsonb "tracker_payload", default: {}, null: false
    t.datetime "updated_at", null: false
    t.string "workspace_path"
    t.index ["identifier"], name: "index_issue_mirrors_on_identifier", unique: true
    t.index ["issue_id"], name: "index_issue_mirrors_on_issue_id", unique: true
    t.index ["runtime_status"], name: "index_issue_mirrors_on_runtime_status"
  end

  create_table "orchestrator_commands", force: :cascade do |t|
    t.string "command_type", null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.text "error"
    t.datetime "expired_at"
    t.bigint "orchestrator_run_id"
    t.jsonb "payload", default: {}, null: false
    t.datetime "requested_at", null: false
    t.datetime "started_at"
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["command_type", "status"], name: "index_orchestrator_commands_on_command_type_and_status"
    t.index ["orchestrator_run_id"], name: "index_orchestrator_commands_on_orchestrator_run_id"
    t.index ["status", "requested_at"], name: "index_orchestrator_commands_on_status_and_requested_at"
  end

  create_table "orchestrator_events", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "event_type", null: false
    t.string "issue_id"
    t.string "issue_identifier"
    t.datetime "occurred_at", null: false
    t.bigint "orchestrator_command_id"
    t.bigint "orchestrator_run_id"
    t.jsonb "payload", default: {}, null: false
    t.string "session_id"
    t.datetime "updated_at", null: false
    t.index ["event_type"], name: "index_orchestrator_events_on_event_type"
    t.index ["issue_id"], name: "index_orchestrator_events_on_issue_id"
    t.index ["occurred_at"], name: "index_orchestrator_events_on_occurred_at"
    t.index ["orchestrator_command_id"], name: "index_orchestrator_events_on_orchestrator_command_id"
    t.index ["orchestrator_run_id"], name: "index_orchestrator_events_on_orchestrator_run_id"
  end

  create_table "orchestrator_runs", force: :cascade do |t|
    t.jsonb "config_snapshot", default: {}, null: false
    t.datetime "created_at", null: false
    t.text "error"
    t.string "hostname"
    t.datetime "last_heartbeat_at"
    t.integer "process_id"
    t.datetime "started_at", null: false
    t.string "status", null: false
    t.datetime "stopped_at"
    t.datetime "updated_at", null: false
    t.index ["last_heartbeat_at"], name: "index_orchestrator_runs_on_last_heartbeat_at"
    t.index ["started_at"], name: "index_orchestrator_runs_on_started_at"
    t.index ["status"], name: "index_orchestrator_runs_on_status"
  end

  create_table "session_mirrors", force: :cascade do |t|
    t.integer "attempt", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.text "error"
    t.integer "input_tokens", default: 0, null: false
    t.string "issue_id", null: false
    t.string "issue_identifier", null: false
    t.jsonb "last_event", default: {}, null: false
    t.integer "output_tokens", default: 0, null: false
    t.string "session_id", null: false
    t.datetime "started_at"
    t.string "status", null: false
    t.integer "total_tokens", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["issue_id", "status"], name: "index_session_mirrors_on_issue_id_and_status"
    t.index ["session_id"], name: "index_session_mirrors_on_session_id", unique: true
  end

  add_foreign_key "orchestrator_commands", "orchestrator_runs"
  add_foreign_key "orchestrator_events", "orchestrator_commands"
  add_foreign_key "orchestrator_events", "orchestrator_runs"
end
