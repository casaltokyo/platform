module LessonPacksHelper
  def pack_in_words(pack) = "#{pack.title}: #{t "lesson_packs.lessons", count: pack.lesson_count}"
  def pack_ends(pack) = t("lesson_packs.ends", day: l(pack.expires_on, format: :long))

  def pack_stands(pack)
    if pack.stopped? then t("lesson_packs.stopped", day: l(pack.stopped_at.to_date, format: :long))
    elsif pack.expired? then t("lesson_packs.expired", day: l(pack.expires_on, format: :long))
    else pack_ends(pack)
    end
  end

  # For the teacher, who is not shown an address: a contact can have no name.
  def pupil_name(pack) = pack.contact&.name || t("open.lessons.index.no_name")

  def pupil_label(pack) = pack.contact&.label || t("gestio.lesson_packs.forgotten")

  # What the law wants on the screen whose button completes the order, and what the mail repeats. Each row is a label
  # with its lines.
  def pack_rows(pack)
    rows = {
      what: [pack_in_words(pack)],
      when: [pack_ends(pack), t("lesson_packs.rows.agreed_days")],
      total: [yen(pack.price)],
      payment: how_a_pack_is_paid(pack),
      money_back: t("lesson_packs.rows.rules")
    }
    rows.compact_blank.transform_keys { t it, scope: "lesson_packs.rows" }
  end

  def pack_offer_in_words(pack_offer) = "#{pack_offer.name_ca}, #{t "lesson_packs.lessons", count: pack_offer.lesson_count, locale: :ca}, #{yens pack_offer.price}"

  def missing_for_packs
    way, texts = LessonPack.missing.partition { it == :way_to_pay }
    [*way.map { link_to t("gestio.lesson_packs.missing.way_to_pay"), gestio_parts_path(anchor: "card_payments"), class: "underline" },
      *texts.map { LegalText.of it }.map { link_to t("gestio.activities.missing.text", name: it.label), gestio_legal_text_text_path(it, "ja"), class: "underline" }]
  end

  def stop_in_words(pack)
    {
      stopped_because: t(pack.stopped_because, scope: "gestio.lesson_packs.stops.new.reasons"),
      stopped_by: pack.stopped_by&.name,
      goes_back: pack.refund_of_stop&.then { yens it.amount } || (t("gestio.lesson_packs.stops.new.nothing") unless pack.paid_before_platform?),
      note: pack.note&.then { simple_format h(it) }
    }
  end

  private

  def how_a_pack_is_paid(pack)
    if (payment = pack.last_payment)
      paid_in_words payment
    elsif pack.offered? && pack.online?
      [online_in_words(pack.price), t("bookings.details.paid_at_once")]
    end
  end
end
