class CreateLegalTextsAndConsents < ActiveRecord::Migration[8.1]
  def change
    create_table :legal_texts, id: :string do |t|
      t.string :purpose, null: false, index: {unique: true}
      # It stays empty: every record with a page has it.
      t.datetime :hidden_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :consents, id: :string do |t|
      t.references :contact, type: :string, null: false, foreign_key: true
      t.references :sentence, type: :string, null: false, foreign_key: {to_table: :legal_texts}
      t.references :edition, type: :string, null: false, foreign_key: true
      t.references :policy_edition, type: :string, foreign_key: {to_table: :editions}
      t.string :form, null: false

      t.timestamps
    end
  end
end
