class CreateDutyTurns < ActiveRecord::Migration[8.1]
  def change
    create_table :duty_turns, id: :string do |t|
      t.references :member, type: :string, null: false, foreign_key: true
      t.date :starts_on, null: false, index: {unique: true}

      t.timestamps
    end

    # When the board was told that it is late. Nil again each time that it begins to wait.
    add_column :conversations, :reminded_at, :datetime
  end
end
