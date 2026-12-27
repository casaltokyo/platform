class NewsletterMailer < ApplicationMailer
  self.part = :newsletter
  helper ActivitiesHelper, NewsletterHelper, TextsHelper

  # Anybody can type any address in the box, and must not fill the incidents of the board with those that get
  # no mail.
  rescue_from(PostmarkGateway::Undeliverable) { Rails.error.report it, handled: true }

  def confirmation(request)
    return unless request.usable? && PostmarkGateway.reaches?(request.email_address)

    @secret = request.secret
    mail to: request.email_address
  end

  # editions are texts of one issue, in the order in which the mail has them: one for whoever reads in that
  # language, and both for whoever has not said. secret opens the page of the subjects of the reader.
  def issue(editions, to:, secret:)
    @editions = editions.each(&:load_texts)
    @issue = editions.first.owner
    @secret = secret
    mail to:, subject: editions.map(&:name).join(" / ") do |format|
      format.text { render plain: render_to_string(formats: :text).gsub(/\n{3,}/, "\n\n") }
      format.html { render layout: "newsletter" }
    end
  end
end
