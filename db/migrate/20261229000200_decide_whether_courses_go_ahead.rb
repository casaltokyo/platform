class DecideWhetherCoursesGoAhead < ActiveRecord::Migration[8.1]
  def change
    change_table :activities do |t|
      t.integer :fewest
      t.datetime :goes_ahead_at
    end

    create_table :course_decisions, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true, index: {unique: true}
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.timestamps
      t.index %i[state due_at]
    end
  end
end
