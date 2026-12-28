class CreateChangesExports < ActiveRecord::Migration[8.1]
  def change
    create_table :changes_exports, id: :string do |t|
      t.references :member, type: :string, null: false, foreign_key: true
      t.string :list, null: false
      t.datetime :since, null: false
      t.integer :number, null: false

      t.timestamps
    end
  end
end
