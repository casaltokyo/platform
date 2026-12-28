# Tells Postmark that somebody left a subject, or came back. Postmark keeps a list of its own for each stream, and
# would go on refusing whoever is in it.
class SuppressionUpdate < ApplicationRecord
  include Claimable

  belongs_to :identity

  def self.ask(identity, subject)
    create!(identity:, subject:) if identity && PostmarkGateway.ready?(part: nil)
  end

  private

  # What is true now, and not when it was asked: two of these can run in any order. Asked again after the request,
  # because another one can have told Postmark the newer answer before this one arrived.
  def work
    loop do
      told = reads?
      PostmarkGateway.current(part: nil).public_send(told ? :allow : :suppress, identity.email_address, stream: PostmarkGateway.stream_of(subject))
      break if told == reads?
    end
  end

  # A job remembers what it has read from the database.
  def reads?
    self.class.uncached do
      contact = identity.reload.contact
      contact&.identity == identity && contact.subjects.include?(subject)
    end
  end
end
