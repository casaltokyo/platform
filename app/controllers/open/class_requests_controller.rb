class Open::ClassRequestsController < Open::BaseController
  include SpamGuarded

  FIELDS = %i[email_address family_name given_name kind level note phone times]

  before_action(only: %i[new create]) { render :unavailable unless Consent.published?(:data_abroad) }
  before_action(only: %i[new create]) { @questions = Consent.missing(:data_abroad, contact: known) }
  guarded_against_spam only: :create
  # So that nobody fills the inbox with the address of somebody else. Without an address everybody would share one count.
  rate_limit to: 5, within: 1.hour, only: :create, if: -> { asked.email_address.present? }, name: "asking for classes", by: -> { Digest::SHA256.hexdigest(asked.email_address.to_s) }, with: :too_many_tries

  def new
    @class_request = ClassRequest.new(email_address: Current.identity&.email_address, phone: known&.phone)
  end

  def create
    asked.send_in(known:, questions: @questions, answer: params[:consent]) ? redirect_to(class_request_path, status: :see_other) : try_again
  end

  def show
  end

  private

  def asked = @class_request ||= ClassRequest.new(params.expect(class_request: FIELDS).merge(language: I18n.locale))
  def known = Current.identity&.contact
end
