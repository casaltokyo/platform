class CreateOutsideEntities < ActiveRecord::Migration[8.1]
  def change
    create_table :outside_entities, id: :string do |t|
      t.string :name, null: false
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    change_table :expenses do |t|
      t.references :outside_entity, type: :string, foreign_key: true
      t.references :personal_link, type: :string, foreign_key: true
    end
  end
end
