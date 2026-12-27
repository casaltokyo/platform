class CreateGoogleCalendars < ActiveRecord::Migration[8.1]
  def change
    create_table :google_calendars, id: :string do |t|
      t.string :name, null: false, index: {unique: true}
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.datetime :check_asked_at
      t.datetime :written_at

      t.timestamps

      t.index %i[state due_at]
    end

    create_table :calendar_repairs, id: :string do |t|
      t.references :google_calendar, type: :string, null: false, foreign_key: true
      t.json :repaired, null: false

      t.timestamps
    end
  end
end
