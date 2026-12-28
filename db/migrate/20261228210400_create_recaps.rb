class CreateRecaps < ActiveRecord::Migration[8.1]
  def change
    create_table :recaps, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true, index: {unique: true}
      t.integer :adults, null: false
      t.integer :minors, null: false
      t.integer :infants, null: false
      t.text :report, null: false
      t.text :next_time
      t.references :post, type: :string, foreign_key: true
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
