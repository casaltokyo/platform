module CorrectionsHelper
  # The name of a record for somebody who may not read Japanese.
  def title_in_list(owner) = Correction::List.title_of(owner) || t("gestio.corrections.no_title")

  def kind_of_record(owner) = t(owner.model_name.i18n_key, scope: "gestio.corrections.records")

  # The words that change, or their meaning when they are in Japanese.
  def shown_change(correction)
    old, new = correction.japanese? ? [correction.old_meaning, correction.new_meaning] : words_of_change(correction)
    language = correction.japanese? ? "en" : correction.language
    tag.p(class: "wrap-anywhere") { safe_join [tag.del(old, lang: language, class: "text-quiet"), " → ", tag.ins(new, lang: language, class: "font-bold no-underline")] }
  end

  def words_of_change(correction) = [correction.old_words, correction.new_words].map { correction.in_words it }

  def correction_button_to(label, url, correction, **) = button_to(label, url, params: {seen: correction.mark}, class: "cursor-pointer underline", **)
end
