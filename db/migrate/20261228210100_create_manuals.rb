class CreateManuals < ActiveRecord::Migration[8.1]
  def change
    create_table :manuals, id: :string do |t|
      t.references :series, type: :string, null: false, foreign_key: true, index: {unique: true}
      t.text :notes
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :manual_tasks, id: :string do |t|
      t.references :manual, type: :string, null: false, foreign_key: true
      t.string :name, null: false
      t.text :details
      # After the day of the activity it is less than 0.
      t.integer :days_before, null: false
      t.string :role
      t.references :responsible, type: :string, foreign_key: {to_table: :members}
      t.references :second_responsible, type: :string, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :mail_texts, id: :string do |t|
      t.references :manual, type: :string, null: false, foreign_key: true
      t.string :name, null: false
      t.integer :days_before
      t.text :body_ca
      t.text :body_ja
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
