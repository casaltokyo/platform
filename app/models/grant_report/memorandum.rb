# What the memorandum of the grant asks of one activity, as texts to paste: only Adobe Reader can fill that form. With
# it goes the proof that the Casal spoke of it in Catalan: its page, its posts and its mails.
class GrantReport::Memorandum
  Message = Data.define(:kind, :day, :text, :address)

  attr_reader :activity

  def initialize(activity)
    @activity = activity
  end

  delegate :recap, to: :activity

  # nil while it is not over, so nobody writes yet that it was held.
  def held
    return true if activity.grant_year
    return false if activity.cancelled?

    true if activity.over?
  end

  # What nothing here says, and the form asks for.
  def by_hand = (activity.kind.course? || activity.purpose == "adult_classes") ? %i[hours partner] : []

  # In a classroom, from the packs. A teacher whose contact was deleted has no name.
  def classes
    packs = activity.lesson_packs.where.not(paid_at: nil).includes(:lessons, :teacher).to_a
    return if packs.empty?

    {pupils: packs.map { it.contact_id || it.id }.uniq.size, lessons: packs.sum { it.lessons.size }, teachers: packs.filter_map(&:teacher).uniq.map(&:label).sort}
  end

  def messages = [page, *posts, *notices].compact

  private

  def page
    edition = activity.live_edition("ca") if activity.visible?
    Message.new(kind: "page", day: edition.published_at.to_date, text: edition.words, address: activity.page_url("ca")) if edition
  end

  def posts
    activity.social_posts.includes(:drafts).flat_map(&:drafts).select { it.posted? && it.language == "ca" }.sort_by(&:posted_at)
      .map { Message.new(kind: it.network, day: it.posted_at.to_date, text: it.text, address: nil) }
  end

  # The words of a member. What the platform adds to them comes from the activity.
  def notices
    activity.guest_notices.where.not(sent_at: nil).where.not(body_ca: nil).order(:sent_at)
      .map { Message.new(kind: "notice", day: it.sent_at.to_date, text: it.body_ca, address: nil) }
  end
end
