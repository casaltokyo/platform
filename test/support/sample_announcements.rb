require "support/sample_conversations"

module SampleAnnouncements
  include SampleConversations

  private

  # As it arrives: a text in one language, and nobody has looked at it.
  def requested(language: "ca", title: "Fira del llibre", ends_on: 1.month.from_now.to_date, **)
    Announcement.create!(organization: "Llibreters Inventats", link: "https://example.com/fira", ends_on:, conversation: conversation("Fem una fira.", subject: title), **).tap { write it, language, title }
  end

  def with_both(**) = requested(**).tap { write it, "ja", "ブックフェア" }

  def approved(**) = with_both(**).tap { it.approve(by: members(:anna), seen: it.mark) || raise(it.obstacles.to_s) }

  def write(announcement, language, title, body: "<p>Vine a la fira.</p>")
    announcement.save_draft language, seen: announcement.newest_edition(language)&.mark, by: nil, title:, blocks: [{kind: "text", body:}]
  end
end
