# What a member reads in the workspace and writes to the bot, to link their Discord account. It works once, and
# comes from the row's id and the server's key, so the database does not hold it.
class DiscordLinkCode < ApplicationRecord
  LIFETIME = 15.minutes
  LENGTH = 8
  # Without the letters and digits that look alike.
  LETTERS = [*"A".."Z", *"2".."9"] - %w[I O]

  belongs_to :member

  scope :usable, -> { where(created_at: LIFETIME.ago..).where(member: Member.current) }

  def self.forget_old = where(created_at: ...LIFETIME.ago).delete_all

  def self.renew(member)
    transaction do
      where(member:).delete_all
      create! member:
    end
  end

  # The member who is linked now, or nil.
  def self.use(typed, outside_id:, name:)
    typed = typed.unicode_normalize(:nfkc).upcase.gsub(/[^A-Z\d]/, "")
    transaction do
      code = usable.find { ActiveSupport::SecurityUtils.secure_compare(it.code, typed) } or next
      code.destroy!
      DiscordAccount.link(code.member, outside_id:, name:).member
    end
  end

  def code
    digest = OpenSSL::HMAC.digest("SHA256", Rails.application.key_generator.generate_key("discord link code"), id)
    digest.bytes.first(LENGTH).map { LETTERS[it % LETTERS.size] }.join
  end

  def ends_at = created_at + LIFETIME
end
