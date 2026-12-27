class CreateEditionsAndBlocks < ActiveRecord::Migration[8.1]
  def change
    create_table :editions, id: :string do |t|
      t.references :owner, polymorphic: true, type: :string, null: false
      t.string :language, null: false
      t.string :state, null: false, default: "draft"
      t.string :title
      t.integer :version, null: false, default: 0
      t.references :source, type: :string, foreign_key: {to_table: :editions}
      t.integer :source_version
      t.references :saved_by, type: :string, foreign_key: {to_table: :members}
      t.string :save_attempt
      t.references :published_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :published_at

      t.timestamps

      %w[draft live].each do |state|
        t.index %i[owner_type owner_id language], unique: true, where: "state = '#{state}'", name: "index_#{state}_editions_on_owner_and_language"
      end
    end

    create_table :blocks, id: :string do |t|
      t.references :edition, type: :string, null: false, foreign_key: true, index: false
      t.string :type, null: false
      t.integer :position, null: false
      t.boolean :hidden, null: false, default: false

      t.timestamps

      t.index %i[edition_id position]
    end
  end
end
