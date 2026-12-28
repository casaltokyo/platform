# Who took the guest list out of the platform as a file, and whether the allergies were in it.
class GuestExport < ApplicationRecord
  belongs_to :activity
  belongs_to :member

  # The file, once it is written down who takes it.
  def self.take(list, by:, allergies:)
    create!(activity: list.activity, member: by, people: list.people.size, with_allergies: allergies)
    GuestList::Spreadsheet.new(list, allergies:).to_s
  end

  def self.forget_old = joins(:activity).merge(Activity.where(ends_at: ..Retention::PARTICIPATION.ago)).delete_all

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
end
