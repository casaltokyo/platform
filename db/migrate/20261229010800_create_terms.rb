class CreateTerms < ActiveRecord::Migration[8.1]
  def change
    create_table :terms, id: :string do |t|
      t.string :season, null: false
      t.integer :year, null: false
      t.references :poster, type: :string, foreign_key: {to_table: :photos, on_delete: :nullify}
      t.boolean :test_data, null: false, default: false

      t.timestamps
      t.index %i[year season], unique: true
    end

    add_reference :activities, :term, type: :string, foreign_key: true
    add_reference :attendees, :child, type: :string, foreign_key: true
  end
end
