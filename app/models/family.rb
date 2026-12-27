# The adults and the children who come together. Every adult of it sees the same children.
class Family < ApplicationRecord
  include Sensitive

  has_many :children, dependent: :destroy
  has_many :contacts, dependent: :nullify

  # Of the adults: those of the children are only for whoever opens it.
  def name = contacts.map(&:label).sort.to_sentence(locale: :ca)

  def take_in(other)
    transaction do
      # Without reading the children, which nobody opened.
      [other.children, other.contacts].each { it.update_all family_id: id, updated_at: Time.current }
      other.reload.destroy!
      reload
    end
  end

  # The last adult stays: nobody would find the children any more.
  def let_go(contact) = with_lock { contacts.excluding(contact).exists? && contact.update!(family: nil) }
end
