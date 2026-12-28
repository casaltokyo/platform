class CountLessonsGivenBefore < ActiveRecord::Migration[8.1]
  def change
    add_column :lesson_packs, :given_before, :integer, null: false, default: 0
  end
end
