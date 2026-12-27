# Forms, personal links and pages of one person, in Catalan or Japanese.
class Open::BaseController < ApplicationController
  include Authentication

  around_action :speak_the_language_of_the_address
  before_action :resume_session

  # For a page of a participant.
  def self.signed_in_only(...) = before_action(-> { ask_to_sign_in unless Current.identity }, ...)

  # For the page of a task that a personal link opens. Every form of the page sends the secret again.
  def self.opened_by_personal_link(task, **)
    before_action(**) do
      @personal_link = PersonalLink.open(params[:secret], task:) or raise ActionController::RoutingError, "Not Found"
    end
  end

  # Addresses of the workspace have no language: give them locale: nil.
  def default_url_options = {locale: (:ja if I18n.locale == :ja)}

  private

  def speak_the_language_of_the_address(&) = I18n.with_locale(params[:locale] || I18n.default_locale, &)

  # The first time, by way of the offer of a passkey, unless the browser has none.
  def enter_by_email(identity)
    destination = open_session(identity, by: :email)
    destination = new_passkey_path(return_to: destination) if params[:passkeys] == "1" && identity.offer_passkey
    redirect_to destination, status: :see_other
  end

  def too_many_tries = redirect_to(sign_in_path, status: :see_other, alert: t("open.too_many_tries"))
end
