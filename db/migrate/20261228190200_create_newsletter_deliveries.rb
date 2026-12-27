class CreateNewsletterDeliveries < ActiveRecord::Migration[8.1]
  def change
    change_table :newsletter_issues do |t|
      t.datetime :sent_at
      t.references :sent_by, type: :string, foreign_key: {to_table: :members}
    end

    create_table :newsletter_issue_batches, id: :string do |t|
      t.references :newsletter_issue, type: :string, null: false, foreign_key: true
      t.string :subject, null: false
      t.datetime :left_at
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at

      t.timestamps
      t.index [:state, :due_at]
    end

    create_table :newsletter_issue_deliveries, id: :string do |t|
      t.references :newsletter_issue, type: :string, null: false, foreign_key: true
      t.references :batch, type: :string, null: false, foreign_key: {to_table: :newsletter_issue_batches}
      t.references :contact, type: :string, foreign_key: true
      t.references :edition, type: :string, null: false, foreign_key: true
      t.references :other_edition, type: :string, foreign_key: {to_table: :editions}
      t.string :state, null: false, default: "waiting"
      t.string :message_id
      t.integer :refusal

      t.timestamps
    end
  end
end
