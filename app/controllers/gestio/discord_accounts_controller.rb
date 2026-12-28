# Each member links their own account, with a code that they write to the bot.
class Gestio::DiscordAccountsController < Gestio::BaseController
  def show
    @account = Current.member.discord_account
    @code = Current.member.discord_link_codes.usable.first
  end

  def create
    DiscordLinkCode.renew Current.member
    redirect_to gestio_discord_account_path, status: :see_other
  end

  def destroy
    Current.member.discord_account&.destroy!
    redirect_to gestio_discord_account_path, status: :see_other, notice: t(".unlinked")
  end
end
