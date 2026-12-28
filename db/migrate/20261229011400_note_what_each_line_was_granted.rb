class NoteWhatEachLineWasGranted < ActiveRecord::Migration[8.1]
  def change
    %w[l1 l2 l3 l4].each do |line|
      add_column :grant_years, "granted_#{line}", :decimal, precision: 12, scale: 2
      add_column :grant_years, "to_justify_#{line}", :decimal, precision: 12, scale: 2
    end
  end
end
