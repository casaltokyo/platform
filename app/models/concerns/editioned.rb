# A record whose text has editions in each language, such as a page or a post. See Edition.
module Editioned
  extend ActiveSupport::Concern

  included do
    has_many :editions, as: :owner, dependent: :destroy, inverse_of: :owner
    # What visitors may see. Public pages read only these.
    has_many :live_editions, -> { live }, as: :owner, class_name: "Edition", inverse_of: :owner
    # Those that were given to somebody to look at its draft, and others about it.
    has_many :personal_links, as: :subject, dependent: :destroy
    has_many :translation_requests, as: :owner, dependent: :destroy, inverse_of: :owner
    has_many :corrections, as: :owner, dependent: :destroy, inverse_of: :owner
    has_many :text_readings, as: :owner, dependent: :destroy, inverse_of: :owner
    has_many :current_editions, -> { where(state: %w[draft live]) }, as: :owner, class_name: "Edition", inverse_of: :owner

    before_destroy :stay_if_needed, prepend: true

    scope :with_live_edition, ->(language = Edition::LANGUAGES) { where(id: Edition.live.where(owner_type: polymorphic_name, language:).select(:owner_id)) }
  end

  class_methods do
    # What a member says when making a copy, as arguments of duplicate.
    def asked_to_duplicate = []

    # Whether visitors can open the pages of this kind at all.
    def on_site? = false
  end

  # For a visitor who reads in this language: the text in it, or in the other one. Nil when nothing
  # was published.
  def edition_for(language) = live_edition(language) || live_editions.first

  def live_edition(language) = live_editions.find { it.language == language.to_s }
  def draft_edition(language) = current_editions.find { it.draft? && it.language == language.to_s }

  def newest_edition(language) = draft_edition(language) || current_editions.find { it.language == language.to_s }

  def newest_editions = Edition::LANGUAGES.filter_map { newest_edition it }

  # What the text in this language is translated from. One that is itself a translation of this
  # language does not count, or each would be behind the other for ever.
  def source_in_other_language(language) = newest_editions.find { ![it.language, it.source&.language].include?(language.to_s) }

  # What the assistant may translate from. A record whose texts it does not write gives nothing.
  def source_to_translate(language) = source_in_other_language(language)

  # What the assistant is told that they are: :private while they are only what somebody sent us.
  def kind_of_texts = :public

  # The one that comes from no other text here, or the only one.
  def first_text = newest_editions.find { !it.source_id } || newest_editions.first

  # That of its first text, or the one a new text begins with.
  def language_written = first_text&.language || Edition::LANGUAGES.first

  # Those that still open the draft, for every member: whoever made one can have left.
  def preview_links = personal_links.usable.where(task: "preview").order(:expires_at)

  def published_editions(language) = editions.published.where(language:)

  def name = newest_editions.filter_map(&:name).first

  # For somebody who reads no Japanese. Nil when nobody has put a Japanese name in English.
  def readable_name = [name, *text_readings.map(&:english_title)].compact.find { !it.match? Correction::JAPANESE }

  # Saves what the editor sends. seen is the mark of the edition that it was opened with: another one
  # by now means that somebody else has saved or published, and raises Edition::Conflict.
  #
  # attempt is the same when a save is repeated because its answer was lost, which is no conflict.
  # Content that is live already is not written again: its translation would be behind for nothing.
  #
  # translated_from is the reading of the text that a first text in this language was made from.
  def save_draft(language, seen:, by:, attempt: nil, translated_from: nil, **content)
    transaction do
      newest = newest_as_seen(language, seen:, attempt:)

      next newest if newest&.live? && newest.says?(**content)

      draft = newest&.draft? ? newest : editions.build(language:, **source_for(newest, language, translated_from))
      draft.write(by:, save_attempt: attempt, **content)
      current_editions.reset
      draft
    end
  end

  # A draft with the whole translation of a text, and up to date with it. When it says what is live already
  # there is no draft, and somebody still has to confirm that the live one is up to date.
  def save_translation(language, from:, seen:, by:, **content)
    transaction do
      save_draft(language, seen:, by:, **content).tap { it.update! source: from, source_version: from.version if it.draft? }
    end
  end

  # Asks the assistant, which writes a draft. seen is as for save_draft. False when there is nothing to translate.
  def ask_for_translation(language, seen:, by:)
    # HasProposals looks at the request, which is not the record that the words are of.
    raise ArgumentError, "A #{self.class.name} never goes to the assistant" if Assistant.off_limits? self.class

    transaction do
      newest = newest_as_seen(language, seen:)
      next false if source_to_translate(language)&.texts.blank?

      translation_requests.create_with(asked_by: by).find_or_create_by!(language:).ask(seen: newest&.mark, by:)
    end
  end

  def discard_draft(language, seen:)
    transaction do
      current_editions.reset
      draft = draft_edition(language) or next
      raise Edition::Conflict.new(draft) unless draft.mark == seen

      draft.discard
      current_editions.reset
    end
  end

  # Takes a text off the site.
  def withdraw(language, seen:)
    transaction do
      current_editions.reset
      live = current_editions.find { it.live? && it.language == language.to_s }
      raise Edition::Conflict.new(live || newest_edition(language)) unless live&.mark == seen

      live.withdraw
      current_editions.reset
    end
  end

  # Somebody has compared the translation with its source, and it is up to date. seen is the mark of the
  # translation, and source the reading of the other text. False when the source is another by now.
  def confirm_translation(language, seen:, source:)
    transaction do
      current_editions.reset
      translation = newest_edition(language)
      raise Edition::Conflict.new(translation) unless translation&.mark == seen

      translation.confirm_translation(source)
    end
  end

  # What the text says that somebody still has to fill in. While there is any, it cannot be published.
  def gaps(edition) = []

  # The activity that the photos and videos of its texts are of, when they do not say so themselves.
  def activity_photographed = nil

  # Whether a text that shows only its title cannot be published.
  def needs_words? = false

  # What the editor offers to add.
  def block_kinds = Block::OF_PAGES

  def home? = false

  # A kind of record can have some without a page. They have no address either.
  def has_page? = false

  # Whether somebody reads its text somewhere, which can be a form or a mail.
  def publishable? = has_page?

  # Whether the editor leads to what its readers will see.
  def previewable? = has_page?

  # Whether the site or the program counts on it. Then it stays, also at its address, and nobody hides or
  # deletes it.
  def needed? = false
  def needed_because = model_name.param_key
  # Whether the text in one language can stop being published while the record stays.
  def withdrawable? = !needed?
  def why_needed = I18n.t("gestio.refusals.needed.#{needed_because}", locale: :ca)

  # The name of the sentence under gestio.texts.refused, when it is not publishable?.
  def unpublishable_because = "no_page"

  # Whether the editor shows what is not text, and what can be done with the record.
  def settings? = true

  # For what an owner does when one of its texts goes live.
  def edition_published
  end

  # A kind of record can take changes for the copy.
  def duplicate(by:, **changes)
    originals = newest_editions.sort_by { it.source_id ? 1 : 0 }
    transaction do
      copy = self.class.create!(attributes_to_duplicate(**changes))
      originals.each_with_object({}) do |original, copies|
        # A translation that is behind stays behind.
        source = original.source && copies[original.source.language]&.then { {source: it, source_version: original.outdated? ? 0 : 1} }
        copies[original.language] = original.copy(owner: copy, title: title_to_duplicate(original.name, **changes), source: nil, source_version: (0 if original.translation?), version: 1, saved_by: by, **source.to_h).tap(&:save!)
        copies[original.language].blocks.each(&:save!)
      end
      copy.reload.tap { it.give_address if is_a? Addressed }
    end
  end

  private

  def stay_if_needed
    return unless needed?

    errors.add :base, :needed, message: why_needed
    throw :abort
  end

  def newest_as_seen(language, seen:, attempt: nil)
    current_editions.reset
    newest = newest_edition(language)
    raise Edition::Conflict.new(newest) unless newest&.mark.to_s == seen.to_s || newest&.saved_by_attempt?(attempt)

    newest
  end

  def attributes_to_duplicate = {test_data:}
  def title_to_duplicate(title) = title

  def source_for(newest, language, translated_from)
    return newest.slice(:source, :source_version) if newest

    other = source_in_other_language(language) or return {}
    {source: other, source_version: [nil, "", other.reading].include?(translated_from) ? other.version : 0}
  end
end
