class CreateHolidayLists < ActiveRecord::Migration[8.1]
  def change
    create_table :holiday_lists, id: :string do |t|
      t.text :content, null: false

      t.timestamps
    end
  end
end
