class LetAPackBeStopped < ActiveRecord::Migration[8.1]
  def change
    change_table :lesson_packs do |t|
      t.datetime :stopped_at
      t.references :stopped_by, type: :string, foreign_key: {to_table: :members}
      t.string :stopped_because
      t.text :note
    end
  end
end
