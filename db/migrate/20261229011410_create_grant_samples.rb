class CreateGrantSamples < ActiveRecord::Migration[8.1]
  def change
    create_table :grant_samples, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true, index: {unique: true}
      t.json :photo_ids, null: false, default: []
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
