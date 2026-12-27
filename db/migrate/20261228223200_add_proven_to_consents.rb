class AddProvenToConsents < ActiveRecord::Migration[8.1]
  def change
    add_column :consents, :proven, :boolean, null: false, default: true
  end
end
