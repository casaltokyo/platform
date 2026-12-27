class AddContactToAccessRecords < ActiveRecord::Migration[8.1]
  def change
    add_reference :access_records, :contact, type: :string, foreign_key: {on_delete: :nullify}
  end
end
