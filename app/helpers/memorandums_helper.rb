module MemorandumsHelper
  def photo_ids_in_words(ids) = Photo.chosen(ids).with_attached_original.map { photo_name it }.to_sentence

  def memorandum_state(activity)
    state = if activity.cancelled? then "cancelled"
    elsif activity.recap then "written"
    elsif activity.dated? && !activity.over? then "not_over"
    elsif activity.dated? then "missing"
    end
    t(state, scope: "gestio.memorandums.states") if state
  end

  # What the memorandum asks and is a few words long, as it is written there.
  def memorandum_facts(memorandum)
    activity, classes = memorandum.activity, memorandum.classes
    {
      title: activity.name,
      held: (t(memorandum.held ? "yes" : "no", scope: "gestio.memorandums") unless memorandum.held.nil?),
      day: (day_of_activity(activity) if activity.dated?),
      attendance: (attendance_in_words(memorandum.recap) if memorandum.recap),
      remarks: (t("gestio.memorandums.states.cancelled") if activity.cancelled?),
      **classes.to_h.except(:teachers), teachers: classes&.dig(:teachers)&.to_sentence
    }.compact_blank
  end

  def message_kind(message)
    network = SocialDraft::NETWORKS[message.kind]
    network ? t("gestio.memorandums.messages.post", network: network.label) : t(message.kind, scope: "gestio.memorandums.messages")
  end

  def attendance_in_words(recap)
    [t("gestio.memorandums.attendance.all", count: recap.adults + recap.minors + recap.infants), *%i[adults minors infants].filter_map { t(it, scope: "gestio.memorandums.attendance", count: recap[it]) if recap[it].positive? }].join(" · ")
  end

  def day_of_activity(activity)
    first, last = [activity.starts_at, activity.ends_at].map(&:to_date)
    (first == last) ? l(first, format: :long) : t("gestio.memorandums.from_to", from: l(first, format: :long), to: l(last, format: :long))
  end
end
