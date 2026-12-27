class CreateExpenses < ActiveRecord::Migration[8.1]
  def change
    create_table :expenses, id: :string do |t|
      t.string :state, null: false, default: "draft"
      t.integer :version, null: false, default: 0
      t.references :submitted_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :submitted_at
      t.references :decided_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :decided_at
      t.text :refusal_reason

      t.references :activity, type: :string, foreign_key: true
      t.references :grant_year, type: :string, foreign_key: true
      t.string :grant_line
      t.string :budget_line
      t.string :category
      t.string :official_type
      t.string :payment_method

      t.string :supplier
      t.string :tax_id
      t.string :number
      t.date :issued_on
      t.date :paid_on
      t.string :description
      t.text :note

      t.integer :total
      t.integer :tax
      t.string :currency, null: false, default: "JPY"
      t.decimal :foreign_total, precision: 12, scale: 2
      t.integer :charged_to_activity
      t.integer :charged_to_grant
      t.integer :charged_to_other_grant
      t.string :other_grant
      t.string :left_out_because
      t.boolean :several_receipts, null: false, default: false
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[state issued_on]
      t.index %i[issued_on total]
    end

    change_table :grant_years do |t|
      t.decimal :rate, precision: 12, scale: 6
      t.string :rate_option
    end
  end
end
