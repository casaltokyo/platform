# Who read the record of a child, and when. RecordedAccess writes them.
class AccessRecord < ApplicationRecord
  include Sensitive

  belongs_to :child
  belongs_to :member, optional: true
  belongs_to :identity, optional: true
  belongs_to :personal_link, optional: true

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def self.keep(children, member:, identity:, personal_link:, exported:)
    transaction do
      children.each { create! child: it, member:, identity:, personal_link:, person: (personal_link&.person unless member), exported: }
    end
  end

  def who = member&.name || person || identity&.email_address
end
