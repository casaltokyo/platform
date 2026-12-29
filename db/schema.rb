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

ActiveRecord::Schema[8.1].define(version: 2026_12_29_100000) do
  create_table "access_codes", id: :string, force: :cascade do |t|
    t.string "identity_id"
    t.integer "wrong_tries", default: 0, null: false
    t.datetime "used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["identity_id"], name: "index_access_codes_on_identity_id"
  end

  create_table "access_records", id: :string, force: :cascade do |t|
    t.string "child_id"
    t.string "member_id"
    t.string "identity_id"
    t.string "personal_link_id"
    t.string "person"
    t.boolean "exported", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "contact_id"
    t.string "attendee_id"
    t.index ["attendee_id"], name: "index_access_records_on_attendee_id"
    t.index ["child_id"], name: "index_access_records_on_child_id"
    t.index ["contact_id"], name: "index_access_records_on_contact_id"
    t.index ["identity_id"], name: "index_access_records_on_identity_id"
    t.index ["member_id"], name: "index_access_records_on_member_id"
    t.index ["personal_link_id"], name: "index_access_records_on_personal_link_id"
  end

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

  create_table "activities", id: :string, force: :cascade do |t|
    t.string "kind_name", null: false
    t.string "phase", default: "tentative", null: false
    t.datetime "starts_at"
    t.datetime "ends_at"
    t.datetime "announced_at"
    t.datetime "hidden_at"
    t.datetime "cancelled_at"
    t.string "cancelled_by_id"
    t.boolean "needs_sign_up", default: true, null: false
    t.datetime "sign_up_opens_at"
    t.datetime "sign_up_closes_at"
    t.integer "places"
    t.string "series_id"
    t.string "venue_id"
    t.string "poster_id"
    t.string "responsible_id"
    t.string "second_responsible_id"
    t.string "grant_year_id"
    t.string "purpose"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "bands_without_place", default: [], null: false
    t.integer "most_adults"
    t.integer "most_minors"
    t.integer "most_infants"
    t.json "asks", default: [], null: false
    t.json "pay_later", default: [], null: false
    t.string "availability", default: "places", null: false
    t.datetime "pay_until"
    t.datetime "refund_until"
    t.datetime "moved_at"
    t.integer "fewest"
    t.datetime "goes_ahead_at"
    t.datetime "told_full_at"
    t.string "term_id"
    t.index ["cancelled_by_id"], name: "index_activities_on_cancelled_by_id"
    t.index ["ends_at"], name: "index_activities_on_ends_at"
    t.index ["grant_year_id", "purpose"], name: "index_activities_on_grant_year_id_and_purpose", unique: true
    t.index ["poster_id"], name: "index_activities_on_poster_id"
    t.index ["responsible_id"], name: "index_activities_on_responsible_id"
    t.index ["second_responsible_id"], name: "index_activities_on_second_responsible_id"
    t.index ["series_id"], name: "index_activities_on_series_id"
    t.index ["starts_at"], name: "index_activities_on_starts_at"
    t.index ["term_id"], name: "index_activities_on_term_id"
    t.index ["venue_id"], name: "index_activities_on_venue_id"
  end

  create_table "activity_folders", id: :string, force: :cascade do |t|
    t.string "activity_id"
    t.string "drive_id"
    t.string "name"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id"], name: "index_activity_folders_on_activity_id", unique: true
    t.index ["state", "due_at"], name: "index_activity_folders_on_state_and_due_at"
  end

  create_table "activity_pairs", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "old_id", null: false
    t.datetime "apart_at"
    t.string "apart_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id", "old_id"], name: "index_activity_pairs_on_activity_id_and_old_id", unique: true
    t.index ["apart_by_id"], name: "index_activity_pairs_on_apart_by_id"
    t.index ["old_id"], name: "index_activity_pairs_on_old_id"
  end

  create_table "addresses", id: :string, force: :cascade do |t|
    t.string "path", null: false
    t.string "kind", null: false
    t.string "owner_type"
    t.string "owner_id"
    t.string "place"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id"], name: "index_addresses_on_owner"
    t.index ["owner_type", "owner_id"], name: "index_current_addresses_on_owner", unique: true, where: "kind = 'current'"
    t.index ["path"], name: "index_addresses_on_path", unique: true
  end

  create_table "albums", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "activity_id"
    t.string "photographer"
    t.datetime "published_at"
    t.string "published_by_id"
    t.index ["activity_id"], name: "index_albums_on_activity_id", unique: true
    t.index ["published_by_id"], name: "index_albums_on_published_by_id"
  end

  create_table "announcements", id: :string, force: :cascade do |t|
    t.string "organization", null: false
    t.string "link"
    t.date "ends_on"
    t.datetime "approved_at"
    t.string "approved_by_id"
    t.string "conversation_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approved_by_id"], name: "index_announcements_on_approved_by_id"
    t.index ["conversation_id"], name: "index_announcements_on_conversation_id", unique: true
  end

  create_table "archived_files", id: :string, force: :cascade do |t|
    t.string "outside_id", null: false
    t.string "name", null: false
    t.string "folder"
    t.integer "byte_size", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["outside_id"], name: "index_archived_files_on_outside_id", unique: true
  end

  create_table "assistant_calls", id: :string, force: :cascade do |t|
    t.string "purpose", null: false
    t.string "kind", null: false
    t.string "model"
    t.string "provider"
    t.integer "input_tokens", null: false
    t.integer "output_tokens", null: false
    t.decimal "cost", precision: 12, scale: 8, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_assistant_calls_on_created_at"
  end

  create_table "attendees", id: :string, force: :cascade do |t|
    t.string "booking_id", null: false
    t.string "category", null: false
    t.text "name"
    t.text "allergies"
    t.integer "age"
    t.boolean "photos_allowed"
    t.integer "amount", default: 0, null: false
    t.datetime "cancelled_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "ticket_code_id"
    t.string "child_id"
    t.index ["booking_id"], name: "index_attendees_on_booking_id"
    t.index ["child_id"], name: "index_attendees_on_child_id"
    t.index ["ticket_code_id"], name: "index_attendees_on_ticket_code_id"
  end

  create_table "blocks", id: :string, force: :cascade do |t|
    t.string "edition_id", null: false
    t.string "type", null: false
    t.integer "position", null: false
    t.boolean "hidden", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "parent_id"
    t.integer "column"
    t.json "settings", default: {}, null: false
    t.index ["edition_id", "position"], name: "index_blocks_on_edition_id_and_position"
  end

  create_table "board_notices", id: :string, force: :cascade do |t|
    t.string "kind", null: false
    t.string "subject_type", null: false
    t.string "subject_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at"
    t.datetime "claimed_at"
    t.index ["state", "due_at"], name: "index_board_notices_on_state_and_due_at"
    t.index ["subject_type", "subject_id"], name: "index_board_notices_on_subject"
  end

  create_table "booking_holds", id: :string, force: :cascade do |t|
    t.string "booking_id", null: false
    t.datetime "ends_at", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_booking_holds_on_booking_id", unique: true
    t.index ["state", "due_at"], name: "index_booking_holds_on_state_and_due_at"
  end

  create_table "booking_messages", id: :string, force: :cascade do |t|
    t.string "booking_id", null: false
    t.string "kind", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "payment_id"
    t.string "refund_id"
    t.string "refund_request_id"
    t.index ["booking_id"], name: "index_booking_messages_on_booking_id"
    t.index ["payment_id"], name: "index_booking_messages_on_payment_id"
    t.index ["refund_id"], name: "index_booking_messages_on_refund_id"
    t.index ["refund_request_id"], name: "index_booking_messages_on_refund_request_id"
    t.index ["state", "due_at"], name: "index_booking_messages_on_state_and_due_at"
  end

  create_table "booking_products", id: :string, force: :cascade do |t|
    t.string "booking_id", null: false
    t.string "rate_id", null: false
    t.integer "amount", default: 0, null: false
    t.datetime "cancelled_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_booking_products_on_booking_id"
    t.index ["rate_id"], name: "index_booking_products_on_rate_id"
  end

  create_table "bookings", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "contact_id"
    t.string "state", null: false
    t.text "name"
    t.text "phone"
    t.string "email_address"
    t.string "language", null: false
    t.string "way_to_pay"
    t.datetime "waiting_since"
    t.datetime "offer_ends_at"
    t.datetime "confirmed_at"
    t.datetime "cancelled_at"
    t.string "cancelled_by_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "browser"
    t.boolean "agreed_to_mail", default: false, null: false
    t.string "added_by_id"
    t.index ["activity_id", "state", "waiting_since"], name: "index_bookings_on_activity_id_and_state_and_waiting_since"
    t.index ["added_by_id"], name: "index_bookings_on_added_by_id"
    t.index ["cancelled_by_id"], name: "index_bookings_on_cancelled_by_id"
    t.index ["contact_id"], name: "index_bookings_on_contact_id"
  end

  create_table "budget_lines", id: :string, force: :cascade do |t|
    t.string "owner_type", null: false
    t.string "owner_id", null: false
    t.string "name", null: false
    t.integer "price"
    t.integer "quantity", default: 1, null: false
    t.text "note"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id"], name: "index_budget_lines_on_owner"
  end

  create_table "calendar_repairs", id: :string, force: :cascade do |t|
    t.string "google_calendar_id", null: false
    t.json "repaired", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["google_calendar_id"], name: "index_calendar_repairs_on_google_calendar_id"
  end

  create_table "calendar_rows", id: :string, force: :cascade do |t|
    t.string "outside_id", null: false
    t.string "name", null: false
    t.string "kind_name", null: false
    t.string "series_name"
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.boolean "cancelled", default: false, null: false
    t.string "settings_digest", null: false
    t.json "notes"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["outside_id"], name: "index_calendar_rows_on_outside_id", unique: true
  end

  create_table "changes_exports", id: :string, force: :cascade do |t|
    t.string "member_id", null: false
    t.string "list", null: false
    t.datetime "since", null: false
    t.integer "number", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_changes_exports_on_member_id"
  end

  create_table "children", id: :string, force: :cascade do |t|
    t.string "family_id", null: false
    t.text "name", null: false
    t.text "birth_date"
    t.text "allergies"
    t.boolean "photos_allowed"
    t.datetime "photos_answered_at"
    t.integer "lock_version", default: 0, null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["family_id"], name: "index_children_on_family_id"
  end

  create_table "consents", id: :string, force: :cascade do |t|
    t.string "contact_id"
    t.string "sentence_id", null: false
    t.string "edition_id", null: false
    t.string "policy_edition_id"
    t.string "form", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "proven", default: true, null: false
    t.string "photo_sender_id"
    t.index ["contact_id"], name: "index_consents_on_contact_id"
    t.index ["edition_id"], name: "index_consents_on_edition_id"
    t.index ["photo_sender_id"], name: "index_consents_on_photo_sender_id"
    t.index ["policy_edition_id"], name: "index_consents_on_policy_edition_id"
    t.index ["sentence_id"], name: "index_consents_on_sentence_id"
  end

  create_table "contact_cleanups", id: :string, force: :cascade do |t|
    t.integer "deleted", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "contact_messages", id: :string, force: :cascade do |t|
    t.string "contact_id", null: false
    t.string "email_address", null: false
    t.text "name", null: false
    t.text "body", null: false
    t.string "language", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "subject"
    t.index ["contact_id"], name: "index_contact_messages_on_contact_id"
    t.index ["state", "due_at"], name: "index_contact_messages_on_state_and_due_at"
  end

  create_table "contacts", id: :string, force: :cascade do |t|
    t.string "family_id"
    t.string "identity_id"
    t.text "name"
    t.text "phone"
    t.string "language"
    t.json "roles", default: [], null: false
    t.integer "lock_version", default: 0, null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "family_messages_stopped_at"
    t.datetime "asked_to_leave_at"
    t.index ["family_id"], name: "index_contacts_on_family_id"
    t.index ["identity_id"], name: "index_contacts_on_identity_id", unique: true
  end

  create_table "conversations", id: :string, force: :cascade do |t|
    t.string "contact_id"
    t.string "member_id"
    t.string "email_address", null: false
    t.text "name"
    t.text "subject"
    t.string "language"
    t.string "state", default: "waiting", null: false
    t.datetime "late_from"
    t.string "settled_by_id"
    t.datetime "settled_at"
    t.datetime "last_message_at", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "reminded_at"
    t.index ["contact_id"], name: "index_conversations_on_contact_id"
    t.index ["email_address"], name: "index_conversations_on_email_address"
    t.index ["last_message_at"], name: "index_conversations_on_last_message_at"
    t.index ["member_id"], name: "index_conversations_on_member_id"
    t.index ["settled_by_id"], name: "index_conversations_on_settled_by_id"
    t.index ["state", "member_id"], name: "index_conversations_on_state_and_member_id"
  end

  create_table "corrections", id: :string, force: :cascade do |t|
    t.string "owner_type", null: false
    t.string "owner_id", null: false
    t.string "language", null: false
    t.string "reading", null: false
    t.string "place", null: false
    t.string "kind", null: false
    t.text "old_words", null: false
    t.text "new_words", null: false
    t.text "old_meaning"
    t.text "new_meaning"
    t.text "reason", null: false
    t.string "state", default: "waiting", null: false
    t.string "decided_by_id"
    t.datetime "decided_at"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["decided_by_id"], name: "index_corrections_on_decided_by_id"
    t.index ["owner_type", "owner_id"], name: "index_corrections_on_owner"
    t.index ["state", "decided_at"], name: "index_corrections_on_state_and_decided_at"
  end

  create_table "course_decisions", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id"], name: "index_course_decisions_on_activity_id", unique: true
    t.index ["state", "due_at"], name: "index_course_decisions_on_state_and_due_at"
  end

  create_table "discord_accounts", id: :string, force: :cascade do |t|
    t.string "member_id", null: false
    t.string "outside_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_discord_accounts_on_member_id", unique: true
    t.index ["outside_id"], name: "index_discord_accounts_on_outside_id", unique: true
  end

  create_table "discord_link_codes", id: :string, force: :cascade do |t|
    t.string "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_discord_link_codes_on_member_id"
  end

  create_table "discord_receipts", id: :string, force: :cascade do |t|
    t.string "member_id", null: false
    t.string "expense_id"
    t.string "outside_id", null: false
    t.string "filename", null: false
    t.text "url"
    t.text "reply_token"
    t.datetime "sent_at", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expense_id"], name: "index_discord_receipts_on_expense_id"
    t.index ["member_id"], name: "index_discord_receipts_on_member_id"
    t.index ["outside_id"], name: "index_discord_receipts_on_outside_id", unique: true
    t.index ["state", "due_at"], name: "index_discord_receipts_on_state_and_due_at"
  end

  create_table "donation_messages", id: :string, force: :cascade do |t|
    t.string "donation_id", null: false
    t.string "refund_id"
    t.string "kind", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["donation_id"], name: "index_donation_messages_on_donation_id"
    t.index ["refund_id"], name: "index_donation_messages_on_refund_id"
    t.index ["state", "due_at"], name: "index_donation_messages_on_state_and_due_at"
  end

  create_table "donations", id: :string, force: :cascade do |t|
    t.string "contact_id"
    t.integer "amount", null: false
    t.text "name"
    t.string "email_address"
    t.string "language", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "activity_id"
    t.index ["activity_id"], name: "index_donations_on_activity_id"
    t.index ["contact_id"], name: "index_donations_on_contact_id"
  end

  create_table "duty_turns", id: :string, force: :cascade do |t|
    t.string "member_id", null: false
    t.date "starts_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_duty_turns_on_member_id"
    t.index ["starts_on"], name: "index_duty_turns_on_starts_on", unique: true
  end

  create_table "edge_purges", id: :string, force: :cascade do |t|
    t.string "tag", null: false
    t.string "reason", null: false
    t.datetime "due_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["due_at"], name: "index_edge_purges_on_due_at"
    t.index ["tag", "reason", "due_at"], name: "index_edge_purges_on_tag_and_reason_and_due_at"
  end

  create_table "edge_requests", id: :string, force: :cascade do |t|
    t.json "tags", null: false
    t.boolean "by_clock", default: false, null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["state", "due_at"], name: "index_edge_requests_on_state_and_due_at"
  end

  create_table "editions", id: :string, force: :cascade do |t|
    t.string "owner_type", null: false
    t.string "owner_id", null: false
    t.string "language", null: false
    t.string "state", default: "draft", null: false
    t.string "title"
    t.integer "version", default: 0, null: false
    t.string "source_id"
    t.integer "source_version"
    t.string "saved_by_id"
    t.string "save_attempt"
    t.string "published_by_id"
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id", "language"], name: "index_draft_editions_on_owner_and_language", unique: true, where: "state = 'draft'"
    t.index ["owner_type", "owner_id", "language"], name: "index_live_editions_on_owner_and_language", unique: true, where: "state = 'live'"
    t.index ["owner_type", "owner_id"], name: "index_editions_on_owner"
    t.index ["published_by_id"], name: "index_editions_on_published_by_id"
    t.index ["saved_by_id"], name: "index_editions_on_saved_by_id"
    t.index ["source_id"], name: "index_editions_on_source_id"
  end

  create_table "expenses", id: :string, force: :cascade do |t|
    t.string "state", default: "draft", null: false
    t.integer "version", default: 0, null: false
    t.string "submitted_by_id"
    t.datetime "submitted_at"
    t.string "decided_by_id"
    t.datetime "decided_at"
    t.text "refusal_reason"
    t.string "activity_id"
    t.string "grant_year_id"
    t.string "grant_line"
    t.string "budget_line"
    t.string "category"
    t.string "official_type"
    t.string "payment_method"
    t.string "supplier"
    t.string "tax_id"
    t.string "number"
    t.date "issued_on"
    t.date "paid_on"
    t.string "description"
    t.text "note"
    t.integer "total"
    t.integer "tax"
    t.string "currency", default: "JPY", null: false
    t.decimal "foreign_total", precision: 12, scale: 2
    t.integer "charged_to_activity"
    t.integer "charged_to_grant"
    t.integer "charged_to_other_grant"
    t.string "other_grant"
    t.string "left_out_because"
    t.boolean "several_receipts", default: false, null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "outside_entity_id"
    t.string "personal_link_id"
    t.string "reimbursement_id"
    t.index ["activity_id"], name: "index_expenses_on_activity_id"
    t.index ["decided_by_id"], name: "index_expenses_on_decided_by_id"
    t.index ["grant_year_id"], name: "index_expenses_on_grant_year_id"
    t.index ["issued_on", "total"], name: "index_expenses_on_issued_on_and_total"
    t.index ["outside_entity_id"], name: "index_expenses_on_outside_entity_id"
    t.index ["personal_link_id"], name: "index_expenses_on_personal_link_id"
    t.index ["reimbursement_id"], name: "index_expenses_on_reimbursement_id"
    t.index ["state", "issued_on"], name: "index_expenses_on_state_and_issued_on"
    t.index ["submitted_by_id"], name: "index_expenses_on_submitted_by_id"
  end

  create_table "families", id: :string, force: :cascade do |t|
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "glossary_entries", id: :string, force: :cascade do |t|
    t.string "catalan", null: false
    t.string "japanese", null: false
    t.string "note"
    t.string "key", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_glossary_entries_on_key", unique: true
  end

  create_table "google_calendars", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "check_asked_at"
    t.datetime "written_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_google_calendars_on_name", unique: true
    t.index ["state", "due_at"], name: "index_google_calendars_on_state_and_due_at"
  end

  create_table "grant_samples", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.json "photo_ids", default: [], null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id"], name: "index_grant_samples_on_activity_id", unique: true
  end

  create_table "grant_years", id: :string, force: :cascade do |t|
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "rate", precision: 12, scale: 6
    t.string "rate_option"
    t.decimal "granted_l1", precision: 12, scale: 2
    t.decimal "to_justify_l1", precision: 12, scale: 2
    t.decimal "granted_l2", precision: 12, scale: 2
    t.decimal "to_justify_l2", precision: 12, scale: 2
    t.decimal "granted_l3", precision: 12, scale: 2
    t.decimal "to_justify_l3", precision: 12, scale: 2
    t.decimal "granted_l4", precision: 12, scale: 2
    t.decimal "to_justify_l4", precision: 12, scale: 2
    t.index ["starts_on"], name: "index_grant_years_on_starts_on", unique: true
  end

  create_table "guest_exports", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "member_id", null: false
    t.integer "people", null: false
    t.boolean "with_allergies", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id"], name: "index_guest_exports_on_activity_id"
    t.index ["member_id"], name: "index_guest_exports_on_member_id"
  end

  create_table "guest_notice_batches", id: :string, force: :cascade do |t|
    t.string "guest_notice_id", null: false
    t.datetime "left_at"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["guest_notice_id"], name: "index_guest_notice_batches_on_guest_notice_id"
    t.index ["state", "due_at"], name: "index_guest_notice_batches_on_state_and_due_at"
  end

  create_table "guest_notice_deliveries", id: :string, force: :cascade do |t|
    t.string "guest_notice_id", null: false
    t.string "batch_id", null: false
    t.string "booking_id"
    t.string "state", default: "waiting", null: false
    t.string "message_id"
    t.integer "refusal"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "contact_id"
    t.index ["batch_id"], name: "index_guest_notice_deliveries_on_batch_id"
    t.index ["booking_id"], name: "index_guest_notice_deliveries_on_booking_id"
    t.index ["contact_id"], name: "index_guest_notice_deliveries_on_contact_id"
    t.index ["guest_notice_id", "booking_id"], name: "idx_on_guest_notice_id_booking_id_4a8dfa3e03", unique: true
  end

  create_table "guest_notices", id: :string, force: :cascade do |t|
    t.string "activity_id"
    t.string "kind", null: false
    t.text "body_ca"
    t.text "body_ja"
    t.json "facts_before"
    t.json "facts_sent"
    t.datetime "signed_up_from"
    t.datetime "sent_at"
    t.string "sent_by_id"
    t.boolean "for_everybody", default: false, null: false
    t.datetime "dismissed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "term_id"
    t.index ["activity_id", "kind"], name: "index_guest_notices_on_what_waits", unique: true, where: "sent_at IS NULL AND dismissed_at IS NULL AND kind != 'message'"
    t.index ["activity_id"], name: "index_guest_notices_on_activity_id"
    t.index ["sent_by_id"], name: "index_guest_notices_on_sent_by_id"
    t.index ["term_id", "kind"], name: "index_guest_notices_on_what_waits_of_a_term", unique: true, where: "sent_at IS NULL AND dismissed_at IS NULL"
    t.index ["term_id"], name: "index_guest_notices_on_term_id"
  end

  create_table "holiday_lists", id: :string, force: :cascade do |t|
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "identities", id: :string, force: :cascade do |t|
    t.string "email_address", null: false
    t.datetime "passkey_offered_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "contact_id"
    t.index ["contact_id"], name: "index_identities_on_contact_id"
    t.index ["email_address"], name: "index_identities_on_email_address", unique: true
  end

  create_table "imported_records", id: :string, force: :cascade do |t|
    t.string "source", null: false
    t.string "outside_id", null: false
    t.string "record_type"
    t.string "record_id"
    t.string "language"
    t.string "text_digest"
    t.string "settings_digest"
    t.string "reading"
    t.json "theirs"
    t.json "notes"
    t.datetime "deleted_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id"], name: "index_imported_records_on_record"
    t.index ["source", "outside_id"], name: "index_imported_records_on_source_and_outside_id", unique: true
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

  create_table "last_saves", id: :string, force: :cascade do |t|
    t.string "record_type", null: false
    t.string "record_id", null: false
    t.string "saved_by_id", null: false
    t.datetime "saved_at", null: false
    t.string "mark", null: false
    t.string "form"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id"], name: "index_last_saves_on_record", unique: true
    t.index ["saved_by_id"], name: "index_last_saves_on_saved_by_id"
  end

  create_table "launch_steps", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "done_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_launch_steps_on_name", unique: true
  end

  create_table "legal_texts", id: :string, force: :cascade do |t|
    t.string "purpose", null: false
    t.datetime "hidden_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["purpose"], name: "index_legal_texts_on_purpose", unique: true
  end

  create_table "lesson_pack_messages", id: :string, force: :cascade do |t|
    t.string "lesson_pack_id", null: false
    t.string "payment_id"
    t.string "refund_id"
    t.string "kind", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_pack_id"], name: "index_lesson_pack_messages_on_lesson_pack_id"
    t.index ["payment_id"], name: "index_lesson_pack_messages_on_payment_id"
    t.index ["refund_id"], name: "index_lesson_pack_messages_on_refund_id"
    t.index ["state", "due_at"], name: "index_lesson_pack_messages_on_state_and_due_at"
  end

  create_table "lesson_packs", id: :string, force: :cascade do |t|
    t.string "contact_id"
    t.string "teacher_id"
    t.string "activity_id"
    t.string "offered_by_id"
    t.string "cancelled_by_id"
    t.string "state", default: "offered", null: false
    t.string "name_ca", null: false
    t.string "name_ja", null: false
    t.integer "lesson_count", null: false
    t.integer "price", null: false
    t.date "expires_on", null: false
    t.string "language", null: false
    t.datetime "agreed_at"
    t.datetime "paid_at"
    t.datetime "cancelled_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "stopped_at"
    t.string "stopped_by_id"
    t.string "stopped_because"
    t.text "note"
    t.integer "given_before", default: 0, null: false
    t.index ["activity_id"], name: "index_lesson_packs_on_activity_id"
    t.index ["cancelled_by_id"], name: "index_lesson_packs_on_cancelled_by_id"
    t.index ["contact_id"], name: "index_lesson_packs_on_contact_id"
    t.index ["offered_by_id"], name: "index_lesson_packs_on_offered_by_id"
    t.index ["state", "expires_on"], name: "index_lesson_packs_on_state_and_expires_on"
    t.index ["stopped_by_id"], name: "index_lesson_packs_on_stopped_by_id"
    t.index ["teacher_id"], name: "index_lesson_packs_on_teacher_id"
  end

  create_table "lessons", id: :string, force: :cascade do |t|
    t.string "lesson_pack_id", null: false
    t.date "given_on", null: false
    t.string "marked_by_id"
    t.string "personal_link_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_pack_id"], name: "index_lessons_on_lesson_pack_id"
    t.index ["marked_by_id"], name: "index_lessons_on_marked_by_id"
    t.index ["personal_link_id"], name: "index_lessons_on_personal_link_id"
  end

  create_table "mail_texts", id: :string, force: :cascade do |t|
    t.string "manual_id", null: false
    t.string "name", null: false
    t.integer "days_before"
    t.text "body_ca"
    t.text "body_ja"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["manual_id"], name: "index_mail_texts_on_manual_id"
  end

  create_table "manual_sources", id: :string, force: :cascade do |t|
    t.string "manual_id", null: false
    t.string "file_kind", null: false
    t.string "file_id", null: false
    t.string "name"
    t.json "tabs", default: [], null: false
    t.json "picked", default: [], null: false
    t.text "text"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["manual_id"], name: "index_manual_sources_on_manual_id"
    t.index ["state", "due_at"], name: "index_manual_sources_on_state_and_due_at"
  end

  create_table "manual_tasks", id: :string, force: :cascade do |t|
    t.string "manual_id", null: false
    t.string "name", null: false
    t.text "details"
    t.integer "days_before", null: false
    t.string "role"
    t.string "responsible_id"
    t.string "second_responsible_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["manual_id"], name: "index_manual_tasks_on_manual_id"
    t.index ["responsible_id"], name: "index_manual_tasks_on_responsible_id"
    t.index ["second_responsible_id"], name: "index_manual_tasks_on_second_responsible_id"
  end

  create_table "manuals", id: :string, force: :cascade do |t|
    t.string "series_id", null: false
    t.text "notes"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["series_id"], name: "index_manuals_on_series_id", unique: true
  end

  create_table "members", id: :string, force: :cascade do |t|
    t.string "identity_id", null: false
    t.string "name", null: false
    t.string "added_by_id"
    t.string "removed_by_id"
    t.datetime "removed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["added_by_id"], name: "index_members_on_added_by_id"
    t.index ["identity_id"], name: "index_current_members_on_identity", unique: true, where: "removed_at IS NULL"
    t.index ["removed_by_id"], name: "index_members_on_removed_by_id"
  end

  create_table "menu_entries", id: :string, force: :cascade do |t|
    t.string "area", null: false
    t.string "parent_id"
    t.integer "position", null: false
    t.string "name_ca", null: false
    t.string "name_ja", null: false
    t.string "link"
    t.datetime "reachable_from"
    t.datetime "hidden_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["parent_id"], name: "index_menu_entries_on_parent_id"
  end

  create_table "message_dispatches", id: :string, force: :cascade do |t|
    t.string "message_id", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id"], name: "index_message_dispatches_on_message_id", unique: true
    t.index ["state", "due_at"], name: "index_message_dispatches_on_state_and_due_at"
  end

  create_table "messages", id: :string, force: :cascade do |t|
    t.string "conversation_id", null: false
    t.string "member_id"
    t.string "kind", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "email_address"
    t.text "name"
    t.string "mail_id"
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
    t.index ["mail_id"], name: "index_messages_on_mail_id"
    t.index ["member_id"], name: "index_messages_on_member_id"
  end

  create_table "newsletter_issue_batches", id: :string, force: :cascade do |t|
    t.string "newsletter_issue_id", null: false
    t.string "subject", null: false
    t.datetime "left_at"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["newsletter_issue_id"], name: "index_newsletter_issue_batches_on_newsletter_issue_id"
    t.index ["state", "due_at"], name: "index_newsletter_issue_batches_on_state_and_due_at"
  end

  create_table "newsletter_issue_deliveries", id: :string, force: :cascade do |t|
    t.string "newsletter_issue_id", null: false
    t.string "batch_id", null: false
    t.string "contact_id"
    t.string "edition_id", null: false
    t.string "other_edition_id"
    t.string "state", default: "waiting", null: false
    t.string "message_id"
    t.integer "refusal"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["batch_id"], name: "index_newsletter_issue_deliveries_on_batch_id"
    t.index ["contact_id"], name: "index_newsletter_issue_deliveries_on_contact_id"
    t.index ["edition_id"], name: "index_newsletter_issue_deliveries_on_edition_id"
    t.index ["newsletter_issue_id"], name: "index_newsletter_issue_deliveries_on_newsletter_issue_id"
    t.index ["other_edition_id"], name: "index_newsletter_issue_deliveries_on_other_edition_id"
  end

  create_table "newsletter_issues", id: :string, force: :cascade do |t|
    t.string "subject", default: "general", null: false
    t.string "purpose"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "sent_at"
    t.string "sent_by_id"
    t.index ["purpose"], name: "index_newsletter_issues_on_purpose", unique: true
    t.index ["sent_by_id"], name: "index_newsletter_issues_on_sent_by_id"
  end

  create_table "other_incomes", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "description", null: false
    t.integer "amount", null: false
    t.string "way", null: false
    t.date "received_on", null: false
    t.string "added_by_id", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id"], name: "index_other_incomes_on_activity_id"
    t.index ["added_by_id"], name: "index_other_incomes_on_added_by_id"
  end

  create_table "outside_entities", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "pack_offers", id: :string, force: :cascade do |t|
    t.string "name_ca", null: false
    t.string "name_ja", null: false
    t.integer "lesson_count", null: false
    t.integer "weeks", null: false
    t.integer "price", null: false
    t.boolean "on_sale", default: true, null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "pages", id: :string, force: :cascade do |t|
    t.string "purpose"
    t.datetime "hidden_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["purpose"], name: "index_pages_on_purpose", unique: true
  end

  create_table "parts", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "switched_on_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_parts_on_name", unique: true
  end

  create_table "passkey_challenges", id: :string, force: :cascade do |t|
    t.string "challenge", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["challenge"], name: "index_passkey_challenges_on_challenge", unique: true
  end

  create_table "passkeys", id: :string, force: :cascade do |t|
    t.string "identity_id", null: false
    t.string "webauthn_id", null: false
    t.string "public_key", null: false
    t.integer "sign_count", limit: 8, null: false
    t.string "device"
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["identity_id"], name: "index_passkeys_on_identity_id"
    t.index ["webauthn_id"], name: "index_passkeys_on_webauthn_id", unique: true
  end

  create_table "past_sales", id: :string, force: :cascade do |t|
    t.string "contact_id"
    t.string "kind", null: false
    t.string "title", null: false
    t.datetime "sold_at", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_past_sales_on_contact_id"
  end

  create_table "payment_fees", id: :string, force: :cascade do |t|
    t.string "payment_id", null: false
    t.integer "amount"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["payment_id"], name: "index_payment_fees_on_payment_id", unique: true
    t.index ["state", "due_at"], name: "index_payment_fees_on_state_and_due_at"
  end

  create_table "payments", id: :string, force: :cascade do |t|
    t.string "payable_type", null: false
    t.string "payable_id", null: false
    t.integer "amount", null: false
    t.json "accepts", null: false
    t.string "way"
    t.string "status", default: "starting", null: false
    t.string "stripe_id"
    t.integer "refused_cards", default: 0, null: false
    t.datetime "received_at"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "received_by_id"
    t.string "person"
    t.string "email_address"
    t.index ["payable_type", "payable_id"], name: "index_payments_on_payable"
    t.index ["received_by_id"], name: "index_payments_on_received_by_id"
    t.index ["state", "due_at"], name: "index_payments_on_state_and_due_at"
    t.index ["stripe_id"], name: "index_payments_on_stripe_id", unique: true
  end

  create_table "personal_link_openings", id: :string, force: :cascade do |t|
    t.string "personal_link_id", null: false
    t.datetime "created_at", null: false
    t.index ["personal_link_id"], name: "index_personal_link_openings_on_personal_link_id"
  end

  create_table "personal_links", id: :string, force: :cascade do |t|
    t.string "task", null: false
    t.string "subject_type", null: false
    t.string "subject_id", null: false
    t.string "person", null: false
    t.datetime "expires_at", null: false
    t.string "added_by_id", null: false
    t.string "cancelled_by_id"
    t.datetime "cancelled_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["added_by_id"], name: "index_personal_links_on_added_by_id"
    t.index ["cancelled_by_id"], name: "index_personal_links_on_cancelled_by_id"
    t.index ["subject_type", "subject_id"], name: "index_personal_links_on_subject"
  end

  create_table "photo_checks", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "photo_id"
    t.string "checked_by_id", null: false
    t.json "people", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "video"
    t.index ["activity_id", "photo_id"], name: "index_photo_checks_on_activity_id_and_photo_id", unique: true
    t.index ["activity_id", "video"], name: "index_photo_checks_on_activity_id_and_video", unique: true
    t.index ["checked_by_id"], name: "index_photo_checks_on_checked_by_id"
    t.index ["photo_id"], name: "index_photo_checks_on_photo_id"
  end

  create_table "photo_refusals", id: :string, force: :cascade do |t|
    t.string "contact_id"
    t.text "name", null: false
    t.string "email_address"
    t.string "source", null: false
    t.string "added_by_id"
    t.datetime "lifted_at"
    t.string "lifted_by_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["added_by_id"], name: "index_photo_refusals_on_added_by_id"
    t.index ["contact_id"], name: "index_photo_refusals_on_contact_id"
    t.index ["email_address"], name: "index_photo_refusals_on_email_address"
    t.index ["lifted_by_id"], name: "index_photo_refusals_on_lifted_by_id"
  end

  create_table "photo_removals", id: :string, force: :cascade do |t|
    t.string "album_name", null: false
    t.string "removed_by_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["removed_by_id"], name: "index_photo_removals_on_removed_by_id"
  end

  create_table "photo_senders", id: :string, force: :cascade do |t|
    t.string "personal_link_id"
    t.string "name"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["personal_link_id"], name: "index_photo_senders_on_personal_link_id"
  end

  create_table "photo_uploads", id: :string, force: :cascade do |t|
    t.string "photo_sender_id", null: false
    t.string "photo_id"
    t.string "folder_id", null: false
    t.integer "byte_size", null: false
    t.string "drive_id"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["folder_id"], name: "index_photo_uploads_on_folder_id"
    t.index ["photo_id"], name: "index_photo_uploads_on_photo_id", unique: true
    t.index ["photo_sender_id"], name: "index_photo_uploads_on_photo_sender_id"
    t.index ["state", "due_at"], name: "index_photo_uploads_on_state_and_due_at"
  end

  create_table "photo_web_versions", id: :string, force: :cascade do |t|
    t.string "photo_id", null: false
    t.string "name", null: false
    t.string "key", null: false
    t.integer "width", null: false
    t.integer "height", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "waiting", default: false, null: false
    t.json "former_keys", default: [], null: false
    t.index ["photo_id", "name", "waiting"], name: "index_photo_web_versions_on_photo_id_and_name_and_waiting", unique: true
  end

  create_table "photos", id: :string, force: :cascade do |t|
    t.string "album_id", null: false
    t.string "description_ca"
    t.string "description_ja"
    t.integer "width", null: false
    t.integer "height", null: false
    t.datetime "held_at"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "in_gallery", default: false, null: false
    t.string "photographer"
    t.datetime "published_at"
    t.string "mark"
    t.index ["album_id"], name: "index_photos_on_album_id"
    t.index ["state", "due_at"], name: "index_photos_on_state_and_due_at"
  end

  create_table "posts", id: :string, force: :cascade do |t|
    t.string "author"
    t.datetime "published_at"
    t.datetime "hidden_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "poster_id"
    t.index ["poster_id"], name: "index_posts_on_poster_id"
    t.index ["published_at"], name: "index_posts_on_published_at"
  end

  create_table "proposals", id: :string, force: :cascade do |t|
    t.string "record_type", null: false
    t.string "record_id", null: false
    t.string "purpose", null: false
    t.string "version"
    t.json "sent"
    t.json "answer"
    t.string "model"
    t.string "provider"
    t.string "decision"
    t.string "decided_by_id"
    t.datetime "decided_at"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["decided_by_id"], name: "index_proposals_on_decided_by_id"
    t.index ["record_type", "record_id"], name: "index_proposals_on_record"
    t.index ["state", "due_at"], name: "index_proposals_on_state_and_due_at"
  end

  create_table "rates", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "category", null: false
    t.string "name_ca"
    t.string "name_ja"
    t.integer "price", null: false
    t.integer "stock"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id", "category"], name: "index_rates_of_age_bands", unique: true, where: "category <> 'product'"
    t.index ["activity_id"], name: "index_rates_on_activity_id"
  end

  create_table "recaps", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.integer "adults", null: false
    t.integer "minors", null: false
    t.integer "infants", null: false
    t.text "report", null: false
    t.text "next_time"
    t.string "post_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id"], name: "index_recaps_on_activity_id", unique: true
    t.index ["post_id"], name: "index_recaps_on_post_id"
  end

  create_table "refund_requests", id: :string, force: :cascade do |t|
    t.string "booking_id", null: false
    t.string "payment_id", null: false
    t.integer "amount", null: false
    t.text "reason"
    t.boolean "moved", default: false, null: false
    t.string "state", default: "waiting", null: false
    t.text "answer"
    t.string "answered_by_id"
    t.datetime "answered_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["answered_by_id"], name: "index_refund_requests_on_answered_by_id"
    t.index ["booking_id"], name: "index_refund_requests_on_booking_id"
    t.index ["payment_id"], name: "index_refund_requests_on_payment_id"
    t.index ["state"], name: "index_refund_requests_on_state"
  end

  create_table "refunds", id: :string, force: :cascade do |t|
    t.string "payment_id"
    t.integer "amount", null: false
    t.string "reason", null: false
    t.string "stripe_id"
    t.datetime "refunded_at"
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "reimbursement_id"
    t.string "decided_by_id"
    t.boolean "by_hand", default: false, null: false
    t.text "note"
    t.string "person"
    t.string "email_address"
    t.index ["decided_by_id"], name: "index_refunds_on_decided_by_id"
    t.index ["payment_id"], name: "index_refunds_on_payment_id"
    t.index ["reimbursement_id"], name: "index_refunds_on_reimbursement_id"
    t.index ["state", "due_at"], name: "index_refunds_on_state_and_due_at"
    t.index ["stripe_id"], name: "index_refunds_on_stripe_id", unique: true
  end

  create_table "registered_addresses", id: :string, force: :cascade do |t|
    t.string "purpose", default: "association", null: false
    t.string "in_japanese", null: false
    t.string "in_latin_letters", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["purpose"], name: "index_registered_addresses_on_purpose", unique: true
  end

  create_table "reimbursements", id: :string, force: :cascade do |t|
    t.string "contact_id"
    t.string "state", default: "pending", null: false
    t.text "person"
    t.integer "amount"
    t.date "paid_on"
    t.string "payment_method"
    t.string "paid_by_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_pending_reimbursements_on_contact", unique: true, where: "state = 'pending'"
    t.index ["contact_id"], name: "index_reimbursements_on_contact_id"
    t.index ["paid_by_id"], name: "index_reimbursements_on_paid_by_id"
    t.index ["state", "paid_on"], name: "index_reimbursements_on_state_and_paid_on"
  end

  create_table "series", id: :string, force: :cascade do |t|
    t.string "name", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_series_on_name", unique: true
  end

  create_table "sessions", id: :string, force: :cascade do |t|
    t.string "identity_id", null: false
    t.string "opened_by", null: false
    t.datetime "last_used_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["identity_id"], name: "index_sessions_on_identity_id"
  end

  create_table "shopping_items", id: :string, force: :cascade do |t|
    t.string "owner_type", null: false
    t.string "owner_id", null: false
    t.string "name", null: false
    t.decimal "quantity", precision: 10, scale: 2
    t.string "unit"
    t.integer "people"
    t.text "note"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id"], name: "index_shopping_items_on_owner"
  end

  create_table "site_files", id: :string, force: :cascade do |t|
    t.string "key", null: false
    t.string "name", null: false
    t.string "content_type", null: false
    t.integer "byte_size", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "social_drafts", id: :string, force: :cascade do |t|
    t.string "social_post_id", null: false
    t.string "network", null: false
    t.string "language", null: false
    t.text "text"
    t.string "written_from"
    t.datetime "posted_at"
    t.string "posted_by_id"
    t.string "photo_id"
    t.datetime "takedown_asked_at"
    t.datetime "taken_down_at"
    t.string "taken_down_by_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "photo_removal_id"
    t.index ["photo_id"], name: "index_social_drafts_on_photo_id"
    t.index ["photo_removal_id"], name: "index_social_drafts_on_photo_removal_id"
    t.index ["posted_by_id"], name: "index_social_drafts_on_posted_by_id"
    t.index ["social_post_id", "network", "language"], name: "index_social_drafts_on_social_post_id_and_network_and_language", unique: true
    t.index ["taken_down_by_id"], name: "index_social_drafts_on_taken_down_by_id"
  end

  create_table "social_posts", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "phase", null: false
    t.string "photo_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id", "phase"], name: "index_social_posts_on_activity_id_and_phase", unique: true
    t.index ["photo_id"], name: "index_social_posts_on_photo_id"
  end

  create_table "stored_files", id: :string, force: :cascade do |t|
    t.string "key", null: false
    t.string "store", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "removed_at"
    t.string "failed_for"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_stored_files_on_key", unique: true
    t.index ["state", "due_at"], name: "index_stored_files_on_state_and_due_at"
  end

  create_table "subscription_requests", id: :string, force: :cascade do |t|
    t.string "email_address", null: false
    t.string "language", null: false
    t.string "edition_id", null: false
    t.string "policy_edition_id", null: false
    t.datetime "confirmed_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["edition_id"], name: "index_subscription_requests_on_edition_id"
    t.index ["email_address"], name: "index_subscription_requests_on_email_address"
    t.index ["policy_edition_id"], name: "index_subscription_requests_on_policy_edition_id"
  end

  create_table "subscriptions", id: :string, force: :cascade do |t|
    t.string "contact_id"
    t.string "consent_id"
    t.string "subject", null: false
    t.string "source", null: false
    t.datetime "left_at"
    t.string "left_because"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "left_address"
    t.datetime "last_sent_at"
    t.index ["consent_id"], name: "index_subscriptions_on_consent_id"
    t.index ["contact_id"], name: "index_subscriptions_on_contact_id"
    t.index ["subject", "left_at"], name: "index_subscriptions_on_subject_and_left_at"
  end

  create_table "suppliers", id: :string, force: :cascade do |t|
    t.string "owner_type", null: false
    t.string "owner_id", null: false
    t.string "name", null: false
    t.string "supplies"
    t.text "phone"
    t.text "email_address"
    t.string "link"
    t.text "note"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id"], name: "index_suppliers_on_owner"
  end

  create_table "suppression_updates", id: :string, force: :cascade do |t|
    t.string "identity_id", null: false
    t.string "subject", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "due_at", null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["identity_id"], name: "index_suppression_updates_on_identity_id"
    t.index ["state", "due_at"], name: "index_suppression_updates_on_state_and_due_at"
  end

  create_table "tasks", id: :string, force: :cascade do |t|
    t.string "subject_type"
    t.string "subject_id"
    t.string "kind"
    t.string "name", null: false
    t.text "details"
    t.date "due_on", null: false
    t.integer "days_before"
    t.string "role"
    t.string "responsible_id"
    t.string "second_responsible_id"
    t.string "manual_task_id"
    t.datetime "done_at"
    t.string "done_by_id"
    t.datetime "told_at"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["done_at", "due_on"], name: "index_tasks_on_done_at_and_due_on"
    t.index ["done_by_id"], name: "index_tasks_on_done_by_id"
    t.index ["responsible_id"], name: "index_tasks_on_responsible_id"
    t.index ["second_responsible_id"], name: "index_tasks_on_second_responsible_id"
    t.index ["subject_type", "subject_id", "kind"], name: "index_undone_tasks_on_kind", unique: true, where: "kind IS NOT NULL AND done_at IS NULL"
    t.index ["subject_type", "subject_id"], name: "index_tasks_on_subject"
  end

  create_table "terms", id: :string, force: :cascade do |t|
    t.string "season", null: false
    t.integer "year", null: false
    t.string "poster_id"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["poster_id"], name: "index_terms_on_poster_id"
    t.index ["year", "season"], name: "index_terms_on_year_and_season", unique: true
  end

  create_table "text_readings", id: :string, force: :cascade do |t|
    t.string "owner_type", null: false
    t.string "owner_id", null: false
    t.string "language", null: false
    t.string "reading", null: false
    t.string "english_title"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id", "language"], name: "index_text_readings_on_owner_type_and_owner_id_and_language", unique: true
  end

  create_table "ticket_codes", id: :string, force: :cascade do |t|
    t.string "activity_id", null: false
    t.string "code", null: false
    t.integer "price", null: false
    t.integer "uses", null: false
    t.string "note"
    t.datetime "withdrawn_at"
    t.string "added_by_id", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_id", "code"], name: "index_ticket_codes_on_activity_id_and_code", unique: true
    t.index ["added_by_id"], name: "index_ticket_codes_on_added_by_id"
  end

  create_table "translation_requests", id: :string, force: :cascade do |t|
    t.string "owner_type", null: false
    t.string "owner_id", null: false
    t.string "language", null: false
    t.string "seen"
    t.string "asked_by_id", null: false
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asked_by_id"], name: "index_translation_requests_on_asked_by_id"
    t.index ["owner_type", "owner_id", "language"], name: "idx_on_owner_type_owner_id_language_6a14645ad5", unique: true
  end

  create_table "venues", id: :string, force: :cascade do |t|
    t.string "name_ca", null: false
    t.string "name_ja", null: false
    t.string "address", null: false
    t.string "station_ca"
    t.string "station_ja"
    t.text "meeting_point_ca"
    t.text "meeting_point_ja"
    t.boolean "test_data", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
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

  add_foreign_key "access_codes", "identities"
  add_foreign_key "access_records", "attendees", on_delete: :cascade
  add_foreign_key "access_records", "children"
  add_foreign_key "access_records", "contacts", on_delete: :nullify
  add_foreign_key "access_records", "identities", on_delete: :nullify
  add_foreign_key "access_records", "members"
  add_foreign_key "access_records", "personal_links", on_delete: :nullify
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "activities", "grant_years"
  add_foreign_key "activities", "members", column: "cancelled_by_id"
  add_foreign_key "activities", "members", column: "responsible_id"
  add_foreign_key "activities", "members", column: "second_responsible_id"
  add_foreign_key "activities", "photos", column: "poster_id", on_delete: :nullify
  add_foreign_key "activities", "series"
  add_foreign_key "activities", "terms"
  add_foreign_key "activities", "venues"
  add_foreign_key "activity_folders", "activities"
  add_foreign_key "activity_pairs", "activities"
  add_foreign_key "activity_pairs", "activities", column: "old_id"
  add_foreign_key "activity_pairs", "members", column: "apart_by_id"
  add_foreign_key "albums", "activities"
  add_foreign_key "albums", "members", column: "published_by_id"
  add_foreign_key "announcements", "conversations"
  add_foreign_key "announcements", "members", column: "approved_by_id"
  add_foreign_key "attendees", "bookings"
  add_foreign_key "attendees", "children"
  add_foreign_key "attendees", "ticket_codes"
  add_foreign_key "blocks", "editions"
  add_foreign_key "booking_holds", "bookings"
  add_foreign_key "booking_messages", "bookings"
  add_foreign_key "booking_messages", "payments"
  add_foreign_key "booking_messages", "refund_requests"
  add_foreign_key "booking_messages", "refunds"
  add_foreign_key "booking_products", "bookings"
  add_foreign_key "booking_products", "rates"
  add_foreign_key "bookings", "activities"
  add_foreign_key "bookings", "contacts"
  add_foreign_key "bookings", "members", column: "added_by_id"
  add_foreign_key "bookings", "members", column: "cancelled_by_id"
  add_foreign_key "calendar_repairs", "google_calendars"
  add_foreign_key "changes_exports", "members"
  add_foreign_key "children", "families"
  add_foreign_key "consents", "contacts"
  add_foreign_key "consents", "editions"
  add_foreign_key "consents", "editions", column: "policy_edition_id"
  add_foreign_key "consents", "legal_texts", column: "sentence_id"
  add_foreign_key "consents", "photo_senders"
  add_foreign_key "contact_messages", "contacts"
  add_foreign_key "contacts", "families"
  add_foreign_key "contacts", "identities"
  add_foreign_key "conversations", "contacts"
  add_foreign_key "conversations", "members"
  add_foreign_key "conversations", "members", column: "settled_by_id"
  add_foreign_key "corrections", "members", column: "decided_by_id"
  add_foreign_key "course_decisions", "activities"
  add_foreign_key "discord_accounts", "members"
  add_foreign_key "discord_link_codes", "members"
  add_foreign_key "discord_receipts", "expenses", on_delete: :nullify
  add_foreign_key "discord_receipts", "members"
  add_foreign_key "donation_messages", "donations"
  add_foreign_key "donation_messages", "refunds"
  add_foreign_key "donations", "activities"
  add_foreign_key "donations", "contacts"
  add_foreign_key "duty_turns", "members"
  add_foreign_key "editions", "editions", column: "source_id"
  add_foreign_key "editions", "members", column: "published_by_id"
  add_foreign_key "editions", "members", column: "saved_by_id"
  add_foreign_key "expenses", "activities"
  add_foreign_key "expenses", "grant_years"
  add_foreign_key "expenses", "members", column: "decided_by_id"
  add_foreign_key "expenses", "members", column: "submitted_by_id"
  add_foreign_key "expenses", "outside_entities"
  add_foreign_key "expenses", "personal_links"
  add_foreign_key "expenses", "reimbursements"
  add_foreign_key "grant_samples", "activities"
  add_foreign_key "guest_exports", "activities"
  add_foreign_key "guest_exports", "members"
  add_foreign_key "guest_notice_batches", "guest_notices"
  add_foreign_key "guest_notice_deliveries", "bookings"
  add_foreign_key "guest_notice_deliveries", "contacts"
  add_foreign_key "guest_notice_deliveries", "guest_notice_batches", column: "batch_id"
  add_foreign_key "guest_notice_deliveries", "guest_notices"
  add_foreign_key "guest_notices", "activities"
  add_foreign_key "guest_notices", "members", column: "sent_by_id"
  add_foreign_key "guest_notices", "terms"
  add_foreign_key "last_saves", "members", column: "saved_by_id"
  add_foreign_key "lesson_pack_messages", "lesson_packs"
  add_foreign_key "lesson_pack_messages", "payments"
  add_foreign_key "lesson_pack_messages", "refunds"
  add_foreign_key "lesson_packs", "activities"
  add_foreign_key "lesson_packs", "contacts"
  add_foreign_key "lesson_packs", "contacts", column: "teacher_id"
  add_foreign_key "lesson_packs", "members", column: "cancelled_by_id"
  add_foreign_key "lesson_packs", "members", column: "offered_by_id"
  add_foreign_key "lesson_packs", "members", column: "stopped_by_id"
  add_foreign_key "lessons", "lesson_packs"
  add_foreign_key "lessons", "members", column: "marked_by_id"
  add_foreign_key "lessons", "personal_links"
  add_foreign_key "mail_texts", "manuals"
  add_foreign_key "manual_sources", "manuals"
  add_foreign_key "manual_tasks", "manuals"
  add_foreign_key "manual_tasks", "members", column: "responsible_id"
  add_foreign_key "manual_tasks", "members", column: "second_responsible_id"
  add_foreign_key "manuals", "series"
  add_foreign_key "members", "identities"
  add_foreign_key "members", "members", column: "added_by_id"
  add_foreign_key "members", "members", column: "removed_by_id"
  add_foreign_key "menu_entries", "menu_entries", column: "parent_id"
  add_foreign_key "message_dispatches", "messages"
  add_foreign_key "messages", "conversations"
  add_foreign_key "messages", "members"
  add_foreign_key "newsletter_issue_batches", "newsletter_issues"
  add_foreign_key "newsletter_issue_deliveries", "contacts"
  add_foreign_key "newsletter_issue_deliveries", "editions"
  add_foreign_key "newsletter_issue_deliveries", "editions", column: "other_edition_id"
  add_foreign_key "newsletter_issue_deliveries", "newsletter_issue_batches", column: "batch_id"
  add_foreign_key "newsletter_issue_deliveries", "newsletter_issues"
  add_foreign_key "newsletter_issues", "members", column: "sent_by_id"
  add_foreign_key "other_incomes", "activities"
  add_foreign_key "other_incomes", "members", column: "added_by_id"
  add_foreign_key "passkeys", "identities"
  add_foreign_key "past_sales", "contacts"
  add_foreign_key "payment_fees", "payments"
  add_foreign_key "payments", "members", column: "received_by_id"
  add_foreign_key "personal_link_openings", "personal_links"
  add_foreign_key "personal_links", "members", column: "added_by_id"
  add_foreign_key "personal_links", "members", column: "cancelled_by_id"
  add_foreign_key "photo_checks", "activities"
  add_foreign_key "photo_checks", "members", column: "checked_by_id"
  add_foreign_key "photo_checks", "photos"
  add_foreign_key "photo_refusals", "contacts"
  add_foreign_key "photo_refusals", "members", column: "added_by_id"
  add_foreign_key "photo_refusals", "members", column: "lifted_by_id"
  add_foreign_key "photo_removals", "members", column: "removed_by_id"
  add_foreign_key "photo_senders", "personal_links"
  add_foreign_key "photo_uploads", "activity_folders", column: "folder_id"
  add_foreign_key "photo_uploads", "photo_senders"
  add_foreign_key "photo_uploads", "photos"
  add_foreign_key "photo_web_versions", "photos"
  add_foreign_key "photos", "albums"
  add_foreign_key "posts", "photos", column: "poster_id", on_delete: :nullify
  add_foreign_key "proposals", "members", column: "decided_by_id"
  add_foreign_key "rates", "activities"
  add_foreign_key "recaps", "activities"
  add_foreign_key "recaps", "posts"
  add_foreign_key "refund_requests", "bookings"
  add_foreign_key "refund_requests", "members", column: "answered_by_id"
  add_foreign_key "refund_requests", "payments"
  add_foreign_key "refunds", "members", column: "decided_by_id"
  add_foreign_key "refunds", "payments"
  add_foreign_key "refunds", "reimbursements"
  add_foreign_key "reimbursements", "contacts"
  add_foreign_key "reimbursements", "members", column: "paid_by_id"
  add_foreign_key "sessions", "identities"
  add_foreign_key "social_drafts", "members", column: "posted_by_id"
  add_foreign_key "social_drafts", "members", column: "taken_down_by_id"
  add_foreign_key "social_drafts", "photo_removals"
  add_foreign_key "social_drafts", "photos"
  add_foreign_key "social_drafts", "social_posts"
  add_foreign_key "social_posts", "activities"
  add_foreign_key "social_posts", "photos"
  add_foreign_key "subscription_requests", "editions"
  add_foreign_key "subscription_requests", "editions", column: "policy_edition_id"
  add_foreign_key "subscriptions", "consents"
  add_foreign_key "subscriptions", "contacts"
  add_foreign_key "suppression_updates", "identities"
  add_foreign_key "tasks", "members", column: "done_by_id"
  add_foreign_key "tasks", "members", column: "responsible_id"
  add_foreign_key "tasks", "members", column: "second_responsible_id"
  add_foreign_key "terms", "photos", column: "poster_id", on_delete: :nullify
  add_foreign_key "ticket_codes", "activities"
  add_foreign_key "ticket_codes", "members", column: "added_by_id"
  add_foreign_key "translation_requests", "members", column: "asked_by_id"
end
