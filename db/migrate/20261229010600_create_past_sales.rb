class CreatePastSales < ActiveRecord::Migration[8.1]
  def change
    create_table :past_sales, id: :string do |t|
      t.references :contact, type: :string, foreign_key: true
      t.string :kind, null: false
      t.string :title, null: false
      t.datetime :sold_at, null: false
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
