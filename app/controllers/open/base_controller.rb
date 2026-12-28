class Open::BaseController < ApplicationController
  include Authentication
  include LanguageOfAddress

  before_action :resume_session

  def self.rate_limit(by: :place, **) = super
  def self.signed_in_only(...) = before_action(-> { ask_to_sign_in unless Current.identity }, ...)

  # For the page of a task that a personal link opens. Every form of the page sends the secret again.
  def self.opened_by_personal_link(task, **)
    before_action(**) do
      @personal_link = PersonalLink.open(params[:secret], task:) or not_found
    end
  end

  private

  # The link of a booking signs nobody in, and shows only its own people.
  def own_booking?(booking) = booking == @booking

  # Where a request comes from. One home has 2^64 addresses of IPv6, which share their first half.
  def place
    address = IPAddr.new(request.remote_ip).native
    (address.ipv6? ? address.mask(64) : address).to_s
  end

  # The block uses up a code or a link and gives its identity. In one transaction, so that a removal of
  # the member at this moment also closes this session. The first time it leads to the offer of a
  # passkey, unless the browser has none or the person asked for the code to add one, or to delete everything.
  def sign_in_by_email
    AccessCode.transaction do
      next unless (identity = yield)

      destination = open_session(identity, by: :email)
      offer = params[:passkeys] == "1" && !destination.start_with?(new_passkey_path, family_deletion_path) && identity.offer_passkey
      offer ? new_passkey_path(return_to: destination) : destination
    end
  end

  # From the page that a link opens, so that the payment can lead back to it.
  def go_to_payment(payable)
    session[:paying] = session[:paying_by_link] = payable.key_to_pay
    redirect_to new_payment_path, status: :see_other
  end

  def too_many_tries = redirect_to(sign_in_path, status: :see_other, alert: t("open.too_many_tries"))
end
