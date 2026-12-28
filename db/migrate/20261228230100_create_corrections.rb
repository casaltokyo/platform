class CreateCorrections < ActiveRecord::Migration[8.1]
  def change
    create_table :text_readings, id: :string do |t|
      t.references :owner, polymorphic: true, type: :string, null: false, index: false
      t.string :language, null: false
      t.string :reading, null: false
      t.string :english_title

      t.timestamps

      t.index %i[owner_type owner_id language], unique: true
    end

    create_table :corrections, id: :string do |t|
      t.references :owner, polymorphic: true, type: :string, null: false
      t.string :language, null: false
      t.string :reading, null: false
      t.string :place, null: false
      t.string :kind, null: false
      t.text :old_words, null: false
      t.text :new_words, null: false
      t.text :old_meaning
      t.text :new_meaning
      t.text :reason, null: false
      t.string :state, null: false, default: "waiting"
      t.references :decided_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :decided_at
      t.integer :lock_version, null: false, default: 0

      t.timestamps

      t.index %i[state decided_at]
    end
  end
end
