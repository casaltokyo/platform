# Publishes the texts of the list with their corrections: those that the member had on the screen, and no others.
#
# corrections and texts are marks: those of the corrections, and those of the drafts that an import left, which go
# out also without any. Each record is a transaction of its own, so one that cannot be published stays in the list
# and holds back no other.
class Correction::Approval
  NotPublishable = Class.new(StandardError)

  # editions are the texts that went out, refused the records with one that cannot be published, and left_out how
  # many of what the member saw was not done.
  attr_reader :editions, :refused, :left_out

  def initialize(corrections:, texts:, by:)
    @corrections, @texts, @by = corrections.to_set, texts.to_set, by
    @editions, @refused, @left_out = [], [], @corrections.size + @texts.size
  end

  def run
    corrections = Correction.waiting.where(id: @corrections.map { Correction.id_in(it) })
    drafts = Edition.draft.where(id: @texts.map { Edition.id_in(it) })
    [*corrections.includes(:owner), *drafts.includes(:owner)].map(&:owner).uniq.each { approve it }
    self
  end

  private

  def approve(owner)
    done, editions = 0, []
    owner.transaction do
      # Somebody can have saved since the list was read, and from here on nobody does.
      owner.reload
      compared = up_to_date(owner)
      owner.newest_editions.each do |edition|
        corrections, unseen = owner.corrections.waiting.of_text(edition).partition { it.mark.in?(@corrections) }
        seen_whole = edition.mark.in?(@texts)
        # The whole draft goes out, so the member has to have seen that it does, and all that is wrong in it.
        next if edition.being_written? || !(edition.draft? ? seen_whole && unseen.empty? : corrections.any?)

        editions << publish(owner, edition, corrections)
        done += corrections.size + (seen_whole ? 1 : 0)
      end
      confirm owner, compared
    end
    @left_out -= done
    @editions.concat editions
  rescue NotPublishable
    @refused << owner
  end

  def publish(owner, edition, corrections)
    before = edition.reading
    if corrections.any?
      words = Correction.put_in(edition.texts, corrections)
      edition = owner.save_draft(edition.language, seen: edition.mark, by: @by, **edition.contents_with(words))
    end
    edition.publish(by: @by) or raise NotPublishable
    owner.current_editions.reset
    corrections.each { it.decide "approved", by: @by }
    follow owner, edition, before
    edition
  end

  # What was read is this same text with its corrections, so nobody has to read it again. The corrections that
  # were not approved are about this one now, unless their words are not there once any more.
  def follow(owner, edition, before)
    return if edition.reading == before

    rest = owner.corrections.where(language: edition.language, reading: before)
    owner.text_readings.find_by(language: edition.language, reading: before)&.update! reading: edition.reading
    owner.text_readings.reset
    rest.refused.update_all reading: edition.reading
    rest.waiting.to_a.each { it.update reading: edition.reading }
  end

  # Whoever read them had both texts side by side, and a translation that was up to date still is.
  def up_to_date(owner)
    owner.newest_editions.select do |edition|
      source = edition.source && owner.newest_edition(edition.source.language)
      source && !edition.outdated? && [edition, source].all? { TextReading.read? it }
    end.map(&:language)
  end

  def confirm(owner, languages)
    languages.each do |language|
      translation = owner.newest_edition(language)
      owner.confirm_translation language, seen: translation.mark, source: owner.newest_edition(translation.source.language).reading
    end
  end
end
