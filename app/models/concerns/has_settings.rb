# A form is open for minutes, and somebody else can save the same record meanwhile. Then it is refused once,
# and shows what is there now.
#
# has_settings :name, :address in the model names what the form shows. The form renders
# "gestio/settings/guard" above its button, and the controller saves with save_settings.
module HasSettings
  extend ActiveSupport::Concern

  included do
    class_attribute :settings
    has_one :last_save, as: :record, dependent: :destroy

    # The record as it is now, when a save was refused because of it.
    attr_reader :saved_meanwhile
  end

  # read is what the form got from settings_read. typed holds the settings that are no attributes, and the
  # block saves them. by is the member, or nil for somebody who is not of the board, and context is that of the
  # validations. False when it was refused, or when something is not valid.
  def save_settings(attributes, read:, by:, typed: {}, context: nil)
    refused_by_block = false
    saved = transaction do
      # What can be changed can depend on what somebody else has just done.
      lock!
      @stored = self.class.find(id)
      assign_attributes attributes
      @typed = settings.to_h { [it, typed.fetch(it) { setting(it) }] }

      @saved_meanwhile = (@stored if @stored.changed_since?(read) && settings_unlike(@stored).any?)
      # Refused, it says too what is not valid: the next click would save what is left in the form.
      validate context if @saved_meanwhile
      raise ActiveRecord::Rollback if @saved_meanwhile || !save(context:)
      raise ActiveRecord::Rollback if (refused_by_block = block_given? && !yield)

      keep_last_save by, read if by
      true
    end || false
    fill_in_again attributes if refused_by_block
    saved
  end

  # For the form: what it shows, and which form it is. One that is shown again was compared with what is
  # stored now.
  def settings_read = "#{(@stored || self).settings_mark} #{SecureRandom.uuid}"

  # A form that is sent again after its own save, because its answer was lost or with the back button, has
  # not missed anything.
  def changed_since?(read)
    mark, form = read.to_s.split
    mark != settings_mark && !(form && last_save&.form == form && last_save.mark == settings_mark)
  end

  # With a key, or whoever has the database could guess what is encrypted there and see that it fits.
  def settings_mark
    OpenSSL::HMAC.hexdigest "SHA256", Rails.application.key_generator.generate_key("settings_mark"), settings.map { setting(it) }.to_json
  end

  # Who left the settings as they are. Nil when something else changed them, such as a publication.
  def settings_saved_by_last = (last_save if last_save&.mark == settings_mark)

  # Those that are not the same as in another copy of the record.
  def settings_unlike(other)
    settings.reject { (@typed || {}).fetch(it) { setting(it) } == other.setting(it) }
  end

  protected

  # In a form that can be compared. Rows of another table count by what they say.
  def setting(name)
    value = public_send(name)
    return value unless value.respond_to?(:proxy_association)

    value.reject(&:marked_for_destruction?).map { it.attributes.except("id", "created_at", "updated_at") }.sort_by(&:to_json)
  end

  private

  # The save took the rows that the form emptied out of memory, and undoing it brought them back only in the
  # database. The form would no longer show them, and so the next save would leave them there.
  def fill_in_again(attributes)
    settings.each { association(it).reset if self.class.reflect_on_association(it)&.collection? }
    assign_attributes attributes
  end

  # A save that changed nothing leaves the settings to whoever changed them. The form is kept only when what
  # it changed is what is there now: a contact without its address gets the next one, and the same form sent
  # again would take that one away too.
  def keep_last_save(member, read)
    now = self.class.find(id)
    mark = now.settings_mark
    return if mark == @stored.settings_mark

    form = read.to_s.split.second unless settings_unlike(@stored).intersect?(settings_unlike(now))
    (last_save || build_last_save).update! saved_by: member, saved_at: Time.current, form:, mark:
  end
end
