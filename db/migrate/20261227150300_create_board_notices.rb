class CreateBoardNotices < ActiveRecord::Migration[8.1]
  def change
    create_table :board_notices, id: :string do |t|
      t.string :kind, null: false
      t.references :subject, polymorphic: true, type: :string, null: false

      t.timestamps
    end
  end
end
