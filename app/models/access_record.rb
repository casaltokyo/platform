# Who read the record of a child, and when. RecordedAccess writes them.
class AccessRecord < ApplicationRecord
  include Sensitive

  belongs_to :child
  belongs_to :member, optional: true
  belongs_to :personal_link, optional: true

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # person is the name of whoever has the link, which is deleted with what it was made for. Nobody else than a
  # member and whoever has a link can read a child of another family.
  def self.keep(children, member:, personal_link:, exported:)
    transaction do
      children.each { create! child: it, member:, personal_link:, person: (personal_link&.person unless member), exported: }
    end
  end

  # Nil for the family itself.
  def who = member&.name || person
end
