# The controller of a form whose record includes SentByVisitor. It says what asked is, and new shows the form with
# the address of whoever is signed in.
module SentByVisitors
  extend ActiveSupport::Concern
  include SpamGuarded

  included do
    before_action(only: %i[new create]) { render :unavailable unless open_for_writing? }
    before_action(only: %i[new create]) { @questions = Consent.missing(:data_abroad, contact: known) }
    guarded_against_spam only: :create
  end

  def create
    return try_again unless asked.send_in(known:, questions: @questions, answer: params[:consent])

    redirect_to({action: :show}, status: :see_other)
  end

  def show
  end

  private

  def open_for_writing? = Consent.published?(:data_abroad)

  def known = Current.identity&.contact
end
