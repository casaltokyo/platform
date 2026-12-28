class CreateCalendarRowsAndActivityPairs < ActiveRecord::Migration[8.1]
  def change
    create_table :calendar_rows, id: :string do |t|
      t.string :outside_id, null: false, index: {unique: true}
      t.string :name, null: false
      t.string :kind_name, null: false
      t.string :series_name
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.boolean :cancelled, null: false, default: false
      t.string :settings_digest, null: false
      t.json :notes
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :activity_pairs, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true, index: false
      t.references :old, type: :string, null: false, foreign_key: {to_table: :activities}
      t.datetime :apart_at
      t.references :apart_by, type: :string, foreign_key: {to_table: :members}

      t.timestamps
      t.index %i[activity_id old_id], unique: true
    end
  end
end
