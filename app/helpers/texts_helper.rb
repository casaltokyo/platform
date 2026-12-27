module TextsHelper
  # What the editor says about a text. A kind of record that is not for the site has words of its own, with the
  # same names under gestio.<records>.texts.
  def text_words(key, record: @record, **)
    t("gestio.#{record.model_name.plural}.texts.#{key}", default: :"gestio.texts.#{key}", **)
  end

  def text_states(record, language)
    draft, live = record.draft_edition(language), record.current_editions.find { it.live? && it.language == language }
    states = [(live ? "live" : "none_live"), ("draft" if draft), ("outdated" if (draft || live)&.outdated?)].compact
    states = ["missing"] unless draft || live
    states.map { text_words "states.#{it}", record: }.join(" · ")
  end

  def language_name(language) = t(language, scope: "gestio.texts.languages")

  # A view that only this kind of record has in the editor, or nil.
  def own_view(name)
    folder = "gestio/#{@record.model_name.plural}"
    "#{folder}/#{name}" if lookup_context.exists?(name, [folder], true)
  end

  # Whether the record had a page when the editor was opened, as text. The buttons next to the settings are for that,
  # also after a change of kind and however many times the settings are saved.
  def opened_with_page = (flash[:opened_with_page] || params[:opened_with_page] if turbo_frame_request?) || @record.has_page?.to_s

  def gaps_in_words(gaps) = gaps.map { "«#{it}»" }.to_sentence(locale: :ca)

  def record_name(record) = record.name || t("gestio.records.untitled")

  def preview_path_of(record, language)
    return polymorphic_path([:gestio, record, :preview], text_language: language) unless record.has_page?

    kind = record.model_name.singular
    public_send :"#{kind}_preview_path", "#{kind}_id": record, locale: locale_of(language)
  end

  def translation_asked(language) = @record.translation_requests.find { it.language == language }
  def translation_path_of(language, **) = polymorphic_path([:gestio, @record, :text, :translation], text_language: language, **)

  # Without its key it would only leave incidents.
  def assistant_ready? = OpenRouterGateway.ready?(part: nil)

  def record_state(record)
    return unless record.has_page?
    return t("gestio.records.states.hidden") if record.hidden_at
    return t("gestio.records.states.not_published") unless record.visible_from

    t("gestio.records.states.scheduled", time: l(record.visible_from, format: :long)) if record.visible_from.future?
  end

  def places_for_menu
    pages = Page.includes(:current_address, :current_editions).filter_map { [record_name(it), it.path] if it.path }.sort
    {t("gestio.menu_entries.form.pages") => pages, t("gestio.menu_entries.form.lists") => [[t("gestio.menu.activities"), activities_path(locale: nil)], [t("gestio.menu.posts"), posts_path(locale: nil)]]}
  end
end
