module PatufetsHelper
  def season_class(term) = "season-#{term.season}"

  # One line when every age costs the same.
  def session_prices(session)
    rates = session.rates.reject(&:product?)
    return [t("public.programmes.session.no_price")] if rates.empty?
    return [t("public.programmes.session.per_child", price: yen(rates.first.price))] if rates.none?(&:adult?) && rates.map(&:price).uniq.one?

    rates.map { "#{rate_name it}: #{yen it.price}" }
  end

  def session_state(session)
    return t("public.programmes.session.cancelled") if session.cancelled?
    return t("public.programmes.session.finished") if session.finished?

    activity_state_in_few_words session
  end

  def takes_children?(session) = session.details? && session.sign_up_state == :open

  def child_in_words(child, on: Date.current) = [child.name, (t("open.families.show.age", count: child.age(on:)) if child.birth_date)].compact.join(", ")

  def photos_of_child(child) = t(child.photos_allowed? ? "allowed" : "refused", scope: "open.families.show.photos")
  def allergies_of_child(child) = child.allergies || t("open.families.show.no_allergies")

  # In the form of the family, when the other parent has changed the child meanwhile.
  def child_setting_in_words(child, name)
    case name
    when :photos_allowed then photos_of_child(child)
    when :allergies then allergies_of_child(child)
    when :birth_date then child.birth_date ? l(child.birth_date, format: :long) : t("open.families.show.no_birth_date")
    else child.public_send(name)
    end
  end

  # For the teacher, with the age of that day.
  def sheet_name(attendee)
    return child_in_words(attendee.child, on: attendee.activity.day) if attendee.child

    [attendee.name || name_of_piece(attendee), (t("open.families.show.age", count: attendee.age) if attendee.age)].compact.join(", ")
  end

  # Whoever refused with the address of the booking can be any of its people. Nobody has said it of whoever a member wrote
  # down.
  def sheet_photos(list, attendee)
    if list.no_photos?(attendee) then "refused"
    elsif list.others_without_photos(attendee.booking).any? then "somebody"
    else attendee.photos_now ? "allowed" : "unknown"
    end
  end

  # For the workspace.
  def season_in_words(season) = t(season, scope: "gestio.terms.seasons")
end
