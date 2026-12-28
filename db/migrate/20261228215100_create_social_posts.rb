class CreateSocialPosts < ActiveRecord::Migration[8.1]
  def change
    create_table :social_posts, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true, index: false
      t.string :phase, null: false
      t.references :photo, type: :string, foreign_key: true
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[activity_id phase], unique: true
    end

    create_table :social_drafts, id: :string do |t|
      t.references :social_post, type: :string, null: false, foreign_key: true, index: false
      t.string :network, null: false
      t.string :language, null: false
      t.text :text
      t.string :written_from
      t.datetime :posted_at
      t.references :posted_by, type: :string, foreign_key: {to_table: :members}
      t.references :photo, type: :string, foreign_key: true
      t.datetime :takedown_asked_at
      t.datetime :taken_down_at
      t.references :taken_down_by, type: :string, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[social_post_id network language], unique: true
    end

    create_table :photo_checks, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true, index: false
      t.references :photo, type: :string, null: false, foreign_key: true
      t.references :checked_by, type: :string, null: false, foreign_key: {to_table: :members}
      t.json :people, null: false

      t.timestamps

      t.index %i[activity_id photo_id], unique: true
    end
  end
end
