# Which version of a text of the old site was read to look for mistakes. A text that is another by now has to be
# read again.
class TextReading < ApplicationRecord
  belongs_to :owner, polymorphic: true

  validates :language, inclusion: Edition::LANGUAGES, uniqueness: {scope: %i[owner_type owner_id]}
  validates :english_title, format: {without: Correction::JAPANESE}, allow_nil: true

  # Whose texts are read: what came from the old site and is still here, in both languages also when one of them
  # was written here.
  def self.owners
    ImportedRecord.wix.of_texts.where(deleted_at: nil).includes(record: %i[current_editions text_readings]).map(&:record).uniq
  end

  # Those that nobody has read as they are now. What a member is writing waits until it is published.
  def self.unread(owners = self.owners)
    owners.flat_map(&:newest_editions).reject { it.being_written? || read?(it) }
  end

  def self.read?(edition) = edition.owner.text_readings.any? { it.language == edition.language && it.reading == edition.reading }

  def edition = owner.newest_edition(language)

  # What an import brought after the first time stays a draft until somebody has read it and approves the list.
  def to_publish? = !!edition&.then { it.draft? && !it.being_written? && it.reading == reading }
end
