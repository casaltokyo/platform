class CreateTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :tasks, id: :string do |t|
      t.references :subject, type: :string, polymorphic: true
      # Which one it is among those of its record, for one that the application asked for.
      t.string :kind
      t.string :name, null: false
      t.text :details
      t.date :due_on, null: false
      t.integer :days_before
      t.string :role
      t.references :responsible, type: :string, foreign_key: {to_table: :members}
      t.references :second_responsible, type: :string, foreign_key: {to_table: :members}
      # It stays when the manual loses that task, to say that this one came from there.
      t.string :manual_task_id
      t.datetime :done_at
      t.references :done_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :told_at
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[done_at due_on]
      t.index %i[subject_type subject_id kind], unique: true, where: "kind IS NOT NULL AND done_at IS NULL", name: "index_undone_tasks_on_kind"
    end
  end
end
