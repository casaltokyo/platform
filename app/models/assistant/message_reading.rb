# Says what a message is about, and drafts the answer.
class Assistant::MessageReading < Assistant::Task
  self.kind = :private
  self.part = :inbox
  self.fields = %i[subject thread]

  MOST_ACTIVITIES = 20

  self.structure = Assistant::Structure.new(
    topic: {type: "string", enum: Message::Reading::TOPICS, description: "What the messages are about."},
    needs_answer: {type: "boolean", description: "Whether a person waits for an answer to anything that they wrote after the last answer."},
    urgent: {type: "boolean", description: "Whether it has to be answered today."},
    summary: {type: "string", description: "What the person says or asks, in Catalan, in one line of at most 150 characters."},
    draft: {type: %w[string null], description: "The answer, in the language of the last message. Null when it needs none."},
    draft_in_catalan: {type: %w[string null], description: "The same answer in Catalan. Null when the draft is in Catalan already, or there is none."}
  )

  private

  # Not among the fields: an activity that changes does not make the answer outdated.
  def question = {today: Date.current.iso8601, activities:, **@fields}

  def activities
    return [] unless Activity.on_site?

    Activity.shown_in(Edition::LANGUAGES).not_cancelled.upcoming.for_calendar.limit(MOST_ACTIVITIES).map do |activity|
      edition = activity.edition_for("ca")
      {name: edition.name, starts_at: activity.starts_at.iso8601, page: activity.web_address(edition.language)}
    end
  end
end
