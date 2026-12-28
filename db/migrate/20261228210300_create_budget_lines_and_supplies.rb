class CreateBudgetLinesAndSupplies < ActiveRecord::Migration[8.1]
  def change
    create_table :budget_lines, id: :string do |t|
      t.references :owner, type: :string, polymorphic: true, null: false
      t.string :name, null: false
      t.integer :price
      t.integer :quantity, null: false, default: 1
      t.text :note
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :shopping_items, id: :string do |t|
      t.references :owner, type: :string, polymorphic: true, null: false
      t.string :name, null: false
      t.decimal :quantity, precision: 10, scale: 2
      t.string :unit
      t.integer :people
      t.text :note
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :suppliers, id: :string do |t|
      t.references :owner, type: :string, polymorphic: true, null: false
      t.string :name, null: false
      t.string :supplies
      t.text :phone
      t.text :email_address
      t.string :link
      t.text :note
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
