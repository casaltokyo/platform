# How an issue reaches its readers. Each of them gets it once, also when it is sent in several times: while mail
# does not leave for everybody, only those whom it reaches get it, and the others can get it later.
module NewsletterIssue::Sending
  extend ActiveSupport::Concern

  included do
    has_many :batches, class_name: "NewsletterIssue::Batch", dependent: :destroy
    has_many :deliveries, class_name: "NewsletterIssue::Delivery"
    # Who sent it to everybody. Before that it can still be changed.
    belongs_to :sent_by, class_name: "Member", optional: true

    validate -> { errors.add :subject, :readonly }, if: -> { sent? && subject_changed? }
  end

  def sent? = sent_at.present?

  # The first one is for whoever receives anything.
  def subjects = welcome? ? Subscription::SUBJECTS : [subject]

  def readers = Contact.where.not(identity: nil).where(id: Subscription.current.where(subject: subjects).select(:contact_id))

  # Those who have not got it yet, and of them those whom mail reaches now.
  def still_to_get = @_still_to_get ||= readers.where.not(id: deliveries.where.not(contact: nil).where.not(state: "skipped").select(:contact_id)).includes(:identity).to_a
  def reached_now = @_reached_now ||= PostmarkGateway.reaches_everybody? ? still_to_get : still_to_get.select { PostmarkGateway.reaches? it.email_address }

  # What a member saw above the button.
  def sending_mark = [subject, *live_editions.map(&:mark).sort, reached_now.size, PostmarkGateway.reaches_everybody?].join(" ")

  # Why it cannot be sent now, by the names of gestio.newsletter_issues.obstacles.
  def obstacles
    return [:already_sent] if sent?

    [
      (:part_off unless PostmarkGateway.ready?(part: :newsletter)),
      (:no_address unless RegisteredAddress.known?),
      *text_obstacles,
      (:welcome_first if PostmarkGateway.reaches_everybody? && !welcome? && !NewsletterIssue.welcome.where.not(sent_at: nil).exists?),
      (:nobody if reached_now.empty?)
    ].compact
  end

  # False when something is in the way, or is not what the member saw.
  def send_out(by:, seen:)
    with_lock do
      @_still_to_get = @_reached_now = nil
      live_editions.reset
      current_editions.reset
      next false if obstacles.any? || sending_mark != seen

      reached_now.group_by { |contact| (subjects & contact.subjects).first }.each do |subject, contacts|
        contacts.each_slice(PostmarkGateway::LARGEST_BATCH) { prepare_batch subject, it }
      end
      update! sent_at: Time.current, sent_by: by if PostmarkGateway.reaches_everybody?
      @_still_to_get = @_reached_now = nil
      true
    end
  end

  private

  def text_obstacles
    Edition::LANGUAGES.filter_map do |language|
      live = live_edition(language)
      if live.nil? then :"no_text_#{language}"
      elsif draft_edition(language) then :"not_approved_#{language}"
      elsif live.outdated? then :"outdated_#{language}"
      elsif !live.ready_to_publish? then :"not_valid_#{language}"
      # Somebody can have refused since it was approved, and a mail does not come back.
      elsif live.missing_photo_checks(again: true).any? then :"people_#{language}"
      end
    end
  end

  def prepare_batch(subject, contacts)
    batches.create!(subject:).fill(contacts.map do |contact|
      edition, other_edition = (contact.language ? [contact.language] : Edition::LANGUAGES).map { live_edition it }
      {newsletter_issue_id: id, contact_id: contact.id, edition_id: edition.id, other_edition_id: other_edition&.id}
    end)
  end
end
