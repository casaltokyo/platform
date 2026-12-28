class CreateLessonPacks < ActiveRecord::Migration[8.1]
  def change
    create_table :pack_offers, id: :string do |t|
      t.string :name_ca, null: false
      t.string :name_ja, null: false
      t.integer :lesson_count, null: false
      t.integer :weeks, null: false
      t.integer :price, null: false
      t.boolean :on_sale, null: false, default: true
      t.boolean :test_data, null: false, default: false
      t.timestamps
    end

    add_column :contact_messages, :subject, :text

    create_table :lesson_packs, id: :string do |t|
      t.references :contact, type: :string, foreign_key: true
      t.references :teacher, type: :string, foreign_key: {to_table: :contacts}
      t.references :activity, type: :string, foreign_key: true
      t.references :offered_by, type: :string, foreign_key: {to_table: :members}
      t.references :cancelled_by, type: :string, foreign_key: {to_table: :members}
      t.string :state, null: false, default: "offered"
      t.string :name_ca, null: false
      t.string :name_ja, null: false
      t.integer :lesson_count, null: false
      t.integer :price, null: false
      t.date :expires_on, null: false
      t.string :language, null: false
      t.datetime :agreed_at
      t.datetime :paid_at
      t.datetime :cancelled_at
      t.boolean :test_data, null: false, default: false
      t.timestamps
      t.index %i[state expires_on]
    end

    create_table :lessons, id: :string do |t|
      t.references :lesson_pack, type: :string, null: false, foreign_key: true
      t.date :given_on, null: false
      t.references :marked_by, type: :string, foreign_key: {to_table: :members}
      t.references :personal_link, type: :string, foreign_key: true
      t.timestamps
    end

    create_table :lesson_pack_messages, id: :string do |t|
      t.references :lesson_pack, type: :string, null: false, foreign_key: true
      t.references :payment, type: :string, foreign_key: true
      t.references :refund, type: :string, foreign_key: true
      t.string :kind, null: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.timestamps
      t.index %i[state due_at]
    end
  end
end
