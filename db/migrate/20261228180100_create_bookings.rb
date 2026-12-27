class CreateBookings < ActiveRecord::Migration[8.1]
  def change
    change_table :activities do |t|
      t.json :bands_without_place, null: false, default: []
      t.integer :most_adults
      t.integer :most_minors
      t.integer :most_infants
      t.json :asks, null: false, default: []
      t.json :pay_later, null: false, default: []
      t.string :availability, null: false, default: "places"
    end

    create_table :bookings, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true, index: false
      t.references :contact, type: :string, foreign_key: true
      t.string :state, null: false
      t.text :name
      t.text :phone
      t.string :email_address
      t.string :language, null: false
      t.string :way_to_pay
      t.datetime :waiting_since
      t.datetime :offer_ends_at
      t.datetime :confirmed_at
      t.datetime :cancelled_at
      t.references :cancelled_by, type: :string, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[activity_id state waiting_since]
    end

    create_table :attendees, id: :string do |t|
      t.references :booking, type: :string, null: false, foreign_key: true
      t.string :category, null: false
      t.text :name
      t.text :allergies
      t.integer :age
      t.boolean :photos_allowed
      t.integer :amount, null: false, default: 0
      t.datetime :cancelled_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :booking_products, id: :string do |t|
      t.references :booking, type: :string, null: false, foreign_key: true
      t.references :rate, type: :string, null: false, foreign_key: true
      t.integer :amount, null: false, default: 0
      t.datetime :cancelled_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :booking_holds, id: :string do |t|
      t.references :booking, type: :string, null: false, foreign_key: true, index: {unique: true}
      t.datetime :ends_at, null: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at

      t.timestamps

      t.index %i[state due_at]
    end
  end
end
