# The mails of an issue that leave in one request.
class NewsletterIssue::Batch < ApplicationRecord
  include Mailing::Batch

  belongs_to :newsletter_issue
  # What its people receive, and so the stream it leaves in. Of the first issue there is a batch for each subject,
  # because Postmark refuses whoever left the subject of a stream.
  enum :subject, Subscription::SUBJECTS.index_by(&:itself), scopes: false, instance_methods: false
  has_many :deliveries, class_name: "NewsletterIssue::Delivery", dependent: :delete_all

  def stream = PostmarkGateway.stream_of(subject)
  def part = :newsletter

  private

  def for_everybody? = newsletter_issue.sent?
  def to_write = deliveries.waiting.includes(:newsletter_issue, :batch, :edition, :other_edition, contact: :identity)
end
