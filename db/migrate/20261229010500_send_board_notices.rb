class SendBoardNotices < ActiveRecord::Migration[8.1]
  def change
    change_table :board_notices do |t|
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      # Without one for those from before, which are never sent, and for the version that still runs during the deploy.
      t.datetime :due_at
      t.datetime :claimed_at
      t.index %i[state due_at]
    end

    # When the board was told that it is full. Nil again when there are places.
    add_column :activities, :told_full_at, :datetime
  end
end
