class ImportedRecord < ApplicationRecord
  belongs_to :record, polymorphic: true, optional: true

  scope :wix, -> { where(source: "wix") }
  scope :of_texts, -> { where.not(language: nil) }
  scope :activity_ids, -> { where(record_type: "Activity").where.not(record_id: nil).select(:record_id) }
  scope :undecided, -> { where.not(theirs: nil) }
  scope :to_look_at, -> { undecided.or(where.not(notes: nil)).order(:id) }

  # What an import of invented data left goes completely, or it would block the real one.
  def self.forget(record)
    rows = where(record:)
    rows.where(test_data: true).delete_all
    rows.update_all deleted_at: Time.current, theirs: nil, notes: nil, updated_at: Time.current
  end

  def deleted? = deleted_at.present?
  def undecided? = theirs.present?

  def edition = record.newest_edition(language)

  def untouched? = reading.present? && edition&.reading == reading

  def their_edition = Edition.unsaved(owner: record, language:, **their_text)

  # seen is the mark of our text and digest that of the other, as the member read them.
  def take_theirs(by:, seen:, digest:)
    decide(digest) do
      update! reading: record.save_draft(language, seen:, by:, **their_text).reading, theirs: nil
    end
  end

  def keep_ours(seen:, digest:) = decide(digest) { edition&.mark.to_s == seen.to_s && update!(theirs: nil) }

  def notes_digest = Digest::SHA256.hexdigest(notes.to_json)

  def looked_at(digest:) = with_lock { notes_digest == digest && update!(notes: nil) }

  private

  def their_text = theirs.deep_symbolize_keys

  def decide(digest)
    with_lock { undecided? && text_digest == digest && yield }
  end
end
