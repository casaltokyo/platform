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

ActiveRecord::Schema[8.1].define(version: 2026_12_27_150400) do
  create_table "action_text_rich_texts", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.text "body"
    t.string "record_type", null: false
    t.string "record_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.string "record_id", null: false
    t.string "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", id: :string, force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", id: :string, force: :cascade do |t|
    t.string "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "board_notices", id: :string, force: :cascade do |t|
    t.string "kind", null: false
    t.string "subject_type", null: false
    t.string "subject_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["subject_type", "subject_id"], name: "index_board_notices_on_subject"
  end

  create_table "incidents", id: :string, force: :cascade do |t|
    t.string "key", null: false
    t.string "kind", null: false
    t.text "reason", null: false
    t.integer "times", default: 0, null: false
    t.string "record_type"
    t.string "record_id"
    t.json "job"
    t.datetime "retried_at"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_unsolved_incidents_on_key", unique: true, where: "closed_at IS NULL"
    t.index ["record_type", "record_id"], name: "index_incidents_on_record"
  end

  create_table "parts", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "switched_on_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_parts_on_name", unique: true
  end

  create_table "webhook_events", id: :string, force: :cascade do |t|
    t.string "source", null: false
    t.string "outside_id", null: false
    t.text "payload"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["source", "outside_id"], name: "index_webhook_events_on_source_and_outside_id", unique: true
    t.index ["state", "due_at"], name: "index_webhook_events_on_state_and_due_at"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
end
