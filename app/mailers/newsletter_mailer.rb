class NewsletterMailer < ApplicationMailer
  self.part = :newsletter
  helper ActivitiesHelper, AnnouncementsHelper, NewsletterHelper

  # Anybody can type any address in the box, and must not fill the incidents of the board with those that get
  # no mail.
  rescue_from(PostmarkGateway::Undeliverable) { Rails.error.report it, handled: true }

  def confirmation(request)
    return unless request.usable? && PostmarkGateway.reaches?(request.email_address)

    @secret = request.secret
    mail to: request.email_address
  end

  # editions are texts of one issue, in the order in which the mail has them: one for whoever reads in that
  # language, and both for whoever has not said. secret opens the page of the subjects of the reader. subject is
  # the one they get it for: that of the issue can change while a batch waits.
  def issue(editions, to:, secret:, subject: editions.first.owner.subject) = write(editions, to:, secret:, subject:)

  # What is saved now, approved or not, for the member who asks. It leaves with the ordinary mail, or it would not
  # reach a member who left the subject.
  def trial(issue, member)
    write issue.newest_editions, to: member.email_address, secret: member.identity.newsletter_secret, subject: issue.subject, mark: "[Prova] "
  end

  private

  def write(editions, to:, secret:, subject:, mark: nil)
    @editions = editions.each(&:load_texts)
    @issue = editions.first.owner
    @secret = secret
    @subject = subject
    # The button that a mail program shows next to the sender.
    headers "List-Unsubscribe" => "<#{I18n.with_locale(editions.first.language) { departure_address }}>", "List-Unsubscribe-Post" => "List-Unsubscribe=One-Click"
    mail to:, subject: "#{mark}#{editions.map(&:name).join(" / ")}" do |format|
      format.text { render plain: render_to_string("newsletter_mailer/issue", formats: :text).gsub(/\n{3,}/, "\n\n") }
      format.html { render "newsletter_mailer/issue", layout: "newsletter" }
    end
  end

  helper_method def departure_address = newsletter_departure_url(secret: @secret, subject: (@subject unless @issue.welcome?))
end
