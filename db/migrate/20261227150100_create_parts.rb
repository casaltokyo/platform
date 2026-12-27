class CreateParts < ActiveRecord::Migration[8.1]
  def change
    create_table :parts, id: :string do |t|
      t.string :name, null: false, index: {unique: true}
      t.datetime :switched_on_at

      t.timestamps
    end
  end
end
