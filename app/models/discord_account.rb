# The Discord account of a member, by which the bot knows who presses a button or sends a receipt.
class DiscordAccount < ApplicationRecord
  belongs_to :member

  def self.of(members) = where(member: members.select(&:current?)).order(:id).to_a

  # Nil for an account that nobody of the board has linked.
  def self.member_of(outside_id) = Member.current.joins(:discord_account).find_by(discord_accounts: {outside_id:})

  # In place of any other of that member, or of that account.
  def self.link(member, outside_id:, name:)
    where(member:).or(where(outside_id:)).destroy_all
    create! member:, outside_id:, name:
  end

  def mention = "<@#{outside_id}>"
end
