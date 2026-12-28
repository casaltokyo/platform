class CreateAnnouncements < ActiveRecord::Migration[8.1]
  def change
    create_table :announcements, id: :string do |t|
      t.string :organization, null: false
      t.string :link
      t.date :ends_on
      t.datetime :approved_at
      t.references :approved_by, type: :string, foreign_key: {to_table: :members}
      t.references :conversation, type: :string, foreign_key: true, index: {unique: true}
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
