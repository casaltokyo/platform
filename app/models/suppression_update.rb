# Tells Postmark that somebody left a subject, or came back. Postmark keeps a list of its own for each stream, and
# would go on refusing whoever is in it.
class SuppressionUpdate < ApplicationRecord
  include Claimable

  belongs_to :identity

  def self.ask(identity, subject)
    create!(identity:, subject:) if identity && PostmarkGateway.ready?(part: nil)
  end

  private

  # What is true now, and not when it was asked: two of these can run in any order.
  def work
    contact = identity.contact
    reads = contact&.identity == identity && contact.subjects.include?(subject)
    PostmarkGateway.current(part: nil).public_send(reads ? :allow : :suppress, identity.email_address, stream: PostmarkGateway.stream_of(subject))
  end
end
