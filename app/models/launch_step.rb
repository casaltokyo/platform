# What a person has confirmed on the way to opening the site: see Launch::Confirmations.
class LaunchStep < ApplicationRecord
  validates :name, presence: true

  def self.done?(name) = exists?(name:)
  def self.finish(name) = create_with(done_at: Time.current).find_or_create_by!(name:)
  def self.undo(name) = where(name:).delete_all
end
