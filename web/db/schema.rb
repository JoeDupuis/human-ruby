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

ActiveRecord::Schema[8.1].define(version: 2026_07_14_000001) do
  create_table "runs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.integer "exit_code"
    t.string "name", default: "", null: false
    t.string "owner_id", null: false
    t.integer "segment_steps", default: 0, null: false
    t.text "source", null: false
    t.string "status", default: "queued", null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.string "visibility", default: "private", null: false
    t.index ["token"], name: "index_runs_on_token", unique: true
  end

  create_table "segments", force: :cascade do |t|
    t.string "claimant_id"
    t.datetime "claimed_at"
    t.text "comment"
    t.datetime "created_at", null: false
    t.string "dispatch_id", null: false
    t.string "edit_url"
    t.string "item_id"
    t.string "outcome"
    t.string "permission_id"
    t.integer "position", null: false
    t.integer "run_id", null: false
    t.string "status", default: "open", null: false
    t.datetime "submitted_at"
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["dispatch_id"], name: "index_segments_on_dispatch_id", unique: true
    t.index ["run_id"], name: "index_segments_on_run_id"
    t.index ["status"], name: "index_segments_on_status"
    t.index ["token"], name: "index_segments_on_token", unique: true
  end

  create_table "stdin_lines", force: :cascade do |t|
    t.string "body", default: "", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.boolean "eof", default: false, null: false
    t.integer "run_id", null: false
    t.datetime "updated_at", null: false
    t.index ["run_id", "consumed_at"], name: "index_stdin_lines_on_run_id_and_consumed_at"
    t.index ["run_id"], name: "index_stdin_lines_on_run_id"
  end

  create_table "terminal_events", force: :cascade do |t|
    t.text "body", default: "", null: false
    t.datetime "created_at", null: false
    t.string "kind", default: "stdout", null: false
    t.integer "run_id", null: false
    t.datetime "updated_at", null: false
    t.index ["run_id"], name: "index_terminal_events_on_run_id"
  end

  add_foreign_key "segments", "runs"
  add_foreign_key "stdin_lines", "runs"
  add_foreign_key "terminal_events", "runs"
end
