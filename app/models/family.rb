# The adults and the children who come together. Every adult of it sees the same children.
class Family < ApplicationRecord
  include Importable
  include Sensitive

  has_many :children, dependent: :destroy
  has_many :contacts, dependent: :nullify

  def name = contacts.includes(:identity).map(&:label).sort.to_sentence(locale: :ca)

  def children_booked? = children.expected.exists?

  def take_in(other)
    transaction do
      # Without reading the children, which nobody opened.
      [other.children, other.contacts].each { it.update_all family_id: id, updated_at: Time.current }
      other.imported_records.update_all record_id: id, updated_at: Time.current
      other.reload.destroy!
      reload
    end
  end

  def let_go(contact) = with_lock { contacts.excluding(contact).exists? && contact.update!(family: nil) }
end
