class CreateLaunchSteps < ActiveRecord::Migration[8.1]
  def change
    create_table :launch_steps, id: :string do |t|
      t.string :name, null: false, index: {unique: true}
      t.datetime :done_at, null: false
      t.timestamps
    end
  end
end
