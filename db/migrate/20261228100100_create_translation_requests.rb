class CreateTranslationRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :translation_requests, id: :string do |t|
      t.references :owner, type: :string, polymorphic: true, null: false, index: false
      t.string :language, null: false
      t.string :seen
      t.references :asked_by, type: :string, null: false, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[owner_type owner_id language], unique: true
    end
  end
end
