class CreateNewsletterIssues < ActiveRecord::Migration[8.1]
  def change
    create_table :newsletter_issues, id: :string do |t|
      t.string :subject, null: false, default: "general"
      t.string :purpose, index: {unique: true}
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
