class CreateWaysToSignIn < ActiveRecord::Migration[8.1]
  def change
    create_table :sessions, id: :string do |t|
      t.references :identity, type: :string, null: false, foreign_key: true
      t.string :opened_by, null: false
      t.datetime :last_used_at, null: false

      t.timestamps
    end

    create_table :access_codes, id: :string do |t|
      t.references :identity, type: :string, foreign_key: true
      t.integer :wrong_tries, null: false, default: 0
      t.datetime :used_at

      t.timestamps
    end

    create_table :passkeys, id: :string do |t|
      t.references :identity, type: :string, null: false, foreign_key: true
      t.string :webauthn_id, null: false, index: {unique: true}
      t.string :public_key, null: false
      t.integer :sign_count, null: false, limit: 8
      t.string :device
      t.datetime :last_used_at

      t.timestamps
    end

    create_table :passkey_challenges, id: :string do |t|
      t.string :challenge, null: false, index: {unique: true}

      t.timestamps
    end
  end
end
