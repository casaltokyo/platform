# Everything the Casal knows about one person. A person can have several addresses, and one of them is
# where the mail goes.
class Contact < ApplicationRecord
  include Importable
  include Sensitive
  include Reader
  include FamilyMessages

  has_settings :name, :email_address, :phone, :language, :roles

  # Nothing uses it any more, and a later version can take the column away.
  self.ignored_columns += ["lock_version"]

  ROLES = %w[creator institution pupil speaker teacher volunteer]
  TIDY = -> { it.unicode_normalize(:nfkc).squish.presence }
  PHONE = /\A\+?[\d ()-]{6,30}\z/

  belongs_to :family, optional: true
  belongs_to :identity, optional: true, autosave: true
  has_many :identities, inverse_of: :contact
  has_many :consents, dependent: :destroy
  has_many :photo_refusals
  has_many :access_records
  has_many :bookings
  has_many :contact_messages, dependent: :destroy
  has_many :conversations, dependent: :destroy
  has_many :donations
  has_many :guest_notice_deliveries, class_name: "GuestNotice::Delivery", dependent: :nullify
  has_many :lesson_packs
  has_many :newsletter_deliveries, class_name: "NewsletterIssue::Delivery", dependent: :nullify
  has_many :past_sales, dependent: :nullify
  has_many :taught_packs, class_name: "LessonPack", foreign_key: :teacher_id, inverse_of: :teacher, dependent: :nullify
  # Of the tasks that this person does without an account, such as marking the lessons that they give.
  has_many :links_to_tasks, class_name: "PersonalLink", as: :subject, dependent: :destroy
  has_many :reimbursements, dependent: :nullify
  has_one :pending_reimbursement, -> { pending }, class_name: "Reimbursement"

  encrypts :name, :phone

  normalizes :name, :phone, with: TIDY
  normalizes :language, with: -> { it.presence }
  normalizes :roles, with: -> { it.compact_blank.uniq.sort }

  delegate :email_address, to: :identity, allow_nil: true

  validates :name, length: {maximum: 100}
  validates :name, presence: true, unless: :address_left?
  validates :phone, format: PHONE, allow_nil: true
  validates :language, inclusion: Edition::LANGUAGES, allow_nil: true
  validate -> { errors.add :roles, :inclusion if (roles - ROLES).any? }
  validate -> { errors.add :email_address, :taken if identity&.contact_id && identity.contact_id != id }

  before_destroy -> { Conversation.forget self }, prepend: true
  before_destroy :leave_behind, prepend: true
  before_destroy :stay_with_pending_bookings, prepend: true
  before_destroy :stay_while_owed_money, prepend: true
  before_destroy :stay_with_lessons_left, prepend: true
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

    def teachers = in_order.select(&:teacher?)

    def in_order = includes(:identity, identities: :member).sort_by { [fold(it.label), it.id] }

    def fold(text) = text.to_s.unicode_normalize(:nfkd).gsub(/[\u0300-\u036f]/, "").downcase.squish
  end

  def email_address=(address)
    before = identity
    self.identity = address.presence && Identity.find_or_initialize_by(email_address: address)
    theirs_already = identity && (identity == before || identity.contact_id == id)
    @_left = before unless theirs_already
  end

  def label = name || email_address
  def teacher? = roles.include?("teacher")

  def kinds = [*roles, ("family" if family_id), ("board" if identities.any?(&:member))].compact.map { I18n.t(it, scope: "gestio.contacts.roles", locale: :ca) }

  def children = family ? family.children : Child.none

  # The family that this person is in, or a new one.
  def join_or_begin_family = with_lock { family || update!(family: Family.new(test_data:)) && family }

  def last_of_family? = family.present? && family.contacts.excluding(self).none?

  def searched_in = [name, phone, phone&.delete("^0-9"), *identities.map(&:email_address), *kinds].compact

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

  def all_photo_refusals = PhotoRefusal.where(contact: self).or(PhotoRefusal.where(contact: nil, email_address: identities.map(&:email_address)))

  def refuses_photos? = all_photo_refusals.standing.exists?

  private

  # Without the main one, the next takes its place.
  def address_left? = identity || identities.without(@_left).any?

  def refuse_address(reason)
    errors.add :email_address, reason
    false
  end

  def let_go_of(identity)
    transaction do
      # The person can come back with this address, and it can also be of somebody else, mistyped here. So a
      # refusal of either one holds for both from now on.
      standing = all_photo_refusals.standing.to_a
      ours, of_the_address = standing.select { it.email_address == identity.email_address }.partition(&:contact_id)
      of_the_address.each { it.copy contact: self } if ours.empty?
      standing.first&.copy contact: nil, email_address: identity.email_address if of_the_address.empty?
      # The records of who opened a child's data keep the address that signed in, which can be of somebody else.
      AccessRecord.where(identity:, person: nil).update_all person: identity.email_address, contact_id: id
      identity.leave_contact
    end
  end

  def keep_address
    left, @_left = @_left, nil
    identity.update! contact: self if identity && identity.contact_id != id
    identities.reset
    let_go_of left if left && left.contact_id == id
    identities.reset
    # Whoever has an address can get mail.
    update! identity: identities.min_by(&:created_at) if identity.nil? && identities.any?
    leave_newsletter because: :no_address, address: left&.email_address if identity.nil?
  end

  # Somebody who still has to come would be on the list without a name or an address.
  def stay_with_pending_bookings
    refuse_to_leave :booked if bookings.pending.any?
  end

  def stay_with_lessons_left
    refuse_to_leave :lessons_left if [*lesson_packs.going_on, *taught_packs.going_on].any? { it.left.positive? }
  end

  def stay_while_owed_money
    refuse_to_leave :money_owed if reimbursements.pending.any?
  end

  def refuse_to_leave(reason)
    errors.add :base, reason, message: I18n.t(reason, scope: "gestio.contacts", locale: :ca)
    throw :abort
  end

  def leave_behind
    [*bookings, *donations, *lesson_packs].each(&:forget_person)
    @_addresses = identities.to_a
    access_records.update_all person: nil
    standing = all_photo_refusals.to_a.each { it.outlive self }.select(&:standing?)
    # The person can come back with any of the addresses.
    (@_addresses.map(&:email_address) - standing.map(&:email_address)).each { standing.first&.copy email_address: it }
  end

  def leave_addresses_and_family
    @_addresses.each(&:leave_contact)
    family.destroy! if last_of_family?
  end
end
