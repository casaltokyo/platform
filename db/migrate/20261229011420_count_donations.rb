class CountDonations < ActiveRecord::Migration[8.1]
  def change
    add_reference :donations, :activity, type: :string, foreign_key: true
  end
end
