class CreateLastSaves < ActiveRecord::Migration[8.1]
  def change
    create_table :last_saves, id: :string do |t|
      t.references :record, type: :string, polymorphic: true, null: false, index: {unique: true}
      t.references :saved_by, type: :string, null: false, foreign_key: {to_table: :members}
      t.datetime :saved_at, null: false
      t.string :mark, null: false
      t.string :form

      t.timestamps
    end
  end
end
