# Everything the Casal knows about one person. A person can have several addresses, and one of them is
# where the mail goes.
class Contact < ApplicationRecord
  include Sensitive

  ROLES = %w[creator institution pupil speaker teacher volunteer]

  belongs_to :family, optional: true
  # The one that the mail goes to. It is also among the identities.
  belongs_to :identity, optional: true, autosave: true
  has_many :identities, inverse_of: :contact
  has_many :consents, dependent: :destroy
  has_many :photo_refusals

  encrypts :name, :phone

  normalizes :name, :phone, with: -> { it.unicode_normalize(:nfkc).squish.presence }
  normalizes :language, with: -> { it.presence }
  normalizes :roles, with: -> { it.compact_blank.uniq.sort }

  delegate :email_address, to: :identity, allow_nil: true

  validates :name, length: {maximum: 100}
  validates :name, presence: true, unless: :identity
  validates :phone, format: /\A\+?[\d ()-]{6,30}\z/, allow_nil: true
  validates :language, inclusion: Edition::LANGUAGES, allow_nil: true
  validate -> { errors.add :roles, :inclusion if (roles - ROLES).any? }
  validate -> { errors.add :email_address, :taken if identity&.contact_id && identity.contact_id != id }

  before_destroy :leave_behind, prepend: true
  after_destroy :leave_addresses_and_family
  after_save :keep_address

  class << self
    # The person with this address. What somebody types proves nothing, so nothing of one who is here already
    # changes: the other attributes are for a new one.
    def for(email_address, **attributes)
      transaction { Identity.for(email_address).contact || create!(email_address:, **attributes) }
    end

    # The names are encrypted, so the database can neither search them nor sort by them.
    def search(text)
      wanted = fold(text)
      in_order.select { |contact| contact.searched_in.any? { fold(it).include? wanted } }
    end

    def in_order = includes(:identity, identities: :member).sort_by { [fold(it.label), it.id] }

    def fold(text) = text.to_s.unicode_normalize(:nfkd).gsub(/[\u0300-\u036f]/, "").downcase.squish
  end

  # The old one is not theirs any more, unless the new one was theirs already.
  def email_address=(address)
    before = identity
    self.identity = address.presence && Identity.find_or_initialize_by(email_address: address)
    theirs_already = identity && (identity == before || identity.contact_id == id)
    @_left = before unless theirs_already
  end

  def label = name || email_address

  # What the board knows them as.
  def kinds = [*roles, ("family" if family_id), ("board" if identities.any?(&:member))].compact.map { I18n.t(it, scope: "gestio.contacts.roles", locale: :ca) }

  # Without this one nobody would find the children, so they are deleted together.
  def last_of_family? = family.present? && family.contacts.excluding(self).none?

  def searched_in = [name, phone, phone&.delete("^0-9"), *identities.map(&:email_address), *kinds].compact

  # Others that can be the same person.
  def look_alikes
    Contact.where.not(id:).in_order.select { |other| %i[name phone].any? { self[it] && Contact.fold(self[it]) == Contact.fold(other[it]) } }
  end

  def other_identities = identities.reject { it == identity }

  # False, with an error, when somebody else has it.
  def add_address(email_address)
    transaction do
      added = Identity.find_or_initialize_by(email_address:)
      next refuse_address(:taken) if added.contact_id && added.contact_id != id
      next refuse_address(:invalid) unless added.update(contact: self)

      identities.reset
      identity ? true : update!(identity: added)
    end
  end

  def remove_address(id) = other_identities.find { it.id == id }&.then { let_go_of it }

  # Those written down for this person, and those that came with one of their addresses.
  def all_photo_refusals = PhotoRefusal.where(contact: self).or(PhotoRefusal.where(contact: nil, email_address: identities.map(&:email_address)))

  def refuses_photos? = all_photo_refusals.standing.exists?

  private

  def refuse_address(reason)
    errors.add :email_address, reason
    false
  end

  # What was said with that address still holds for this person.
  def let_go_of(identity)
    transaction do
      PhotoRefusal.where(contact: nil, email_address: identity.email_address).find_each { it.update! contact: self }
      identity.leave_contact
    end
  end

  def keep_address
    left, @_left = @_left, nil
    let_go_of left if left && left.contact_id == id
    identity.update! contact: self if identity && identity.contact_id != id
    identities.reset
  end

  # Their photos are not used either once they are gone.
  def leave_behind
    all_photo_refusals.each { it.outlive self }
    @_addresses = identities.to_a
  end

  def leave_addresses_and_family
    @_addresses.each(&:leave_contact)
    family.destroy! if last_of_family?
  end
end
