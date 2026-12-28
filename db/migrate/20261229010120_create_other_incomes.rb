class CreateOtherIncomes < ActiveRecord::Migration[8.1]
  def change
    create_table :other_incomes, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true
      t.string :description, null: false
      t.integer :amount, null: false
      t.string :way, null: false
      t.date :received_on, null: false
      t.references :added_by, type: :string, null: false, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
