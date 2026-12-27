class CreateActivities < ActiveRecord::Migration[8.1]
  def change
    create_table :series, id: :string do |t|
      t.string :name, null: false
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index :name, unique: true
    end

    create_table :venues, id: :string do |t|
      t.string :name_ca, null: false
      t.string :name_ja, null: false
      t.string :address, null: false
      t.string :station_ca
      t.string :station_ja
      t.text :meeting_point_ca
      t.text :meeting_point_ja
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :grant_years, id: :string do |t|
      t.date :starts_on, null: false
      t.date :ends_on, null: false

      t.timestamps

      t.index :starts_on, unique: true
    end

    create_table :activities, id: :string do |t|
      t.string :kind_name, null: false
      t.string :phase, null: false, default: "tentative"
      t.datetime :starts_at
      t.datetime :ends_at
      t.datetime :announced_at
      t.datetime :hidden_at
      t.datetime :cancelled_at
      t.references :cancelled_by, type: :string, foreign_key: {to_table: :members}
      t.boolean :needs_sign_up, null: false, default: true
      t.datetime :sign_up_opens_at
      t.datetime :sign_up_closes_at
      t.integer :places
      t.references :series, type: :string, foreign_key: true
      t.references :venue, type: :string, foreign_key: true
      t.references :poster, type: :string, foreign_key: {to_table: :photos, on_delete: :nullify}
      t.references :responsible, type: :string, foreign_key: {to_table: :members}
      t.references :second_responsible, type: :string, foreign_key: {to_table: :members}
      t.references :grant_year, type: :string, foreign_key: true, index: false
      t.string :purpose
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index :starts_at
      t.index :ends_at
      t.index %i[grant_year_id purpose], unique: true
    end

    create_table :rates, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true
      t.string :category, null: false
      t.string :name_ca
      t.string :name_ja
      t.integer :price, null: false
      t.integer :stock

      t.timestamps

      t.index %i[activity_id category], unique: true, where: "category <> 'product'", name: "index_rates_of_age_bands"
    end
  end
end
