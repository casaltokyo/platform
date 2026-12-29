class LetWhoeverSendsPhotosConsent < ActiveRecord::Migration[8.1]
  def change
    add_reference :consents, :photo_sender, type: :string, foreign_key: true
  end
end
