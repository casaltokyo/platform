module BookingsHelper
  def sign_up_here?(activity) = part_on?(:sign_ups) && Booking.open_for?(activity)

  # For the workspace: what is missing when the dates say that the sign-up is open and the form is not shown.
  def missing_for_sign_up(activity)
    # A form that was refused can lack a date or a price.
    return [] if activity.changed_for_autosave? || activity.sign_up_state != :open

    way, texts = Booking.missing_for(activity).partition { it == :way_to_pay }
    scope = "gestio.activities.missing"
    [(link_to t("part", scope:), gestio_parts_path(anchor: "sign_ups"), class: "underline", data: {turbo_frame: "_top"} unless part_on?(:sign_ups)),
      *way.map { link_to t(it, scope:), "#pay_later", class: "underline", data: {turbo: false} },
      *texts.map { LegalText.of it }.map { link_to t("text", scope:, name: it.label), gestio_legal_text_text_path(it, "ja"), class: "underline", data: {turbo_frame: "_top"} }].compact
  end

  def slug_of(activity) = activity.path.delete_prefix("#{Activity.folder}/")

  # A family that is signed in ticks its children instead of counting them, unless it had counted some before.
  def bands_to_count(booking, numbers)
    bands = booking.activity.bands_on_offer
    booking.picks_children? ? bands.select { it == "adult" || numbers[:places][it].to_i.positive? } : bands
  end

  def places_to_choose(left) = 0..[left, Booking::MOST_OF_ONE].compact.min

  def name_of_activity(activity) = (activity.edition_for(I18n.locale) || activity).name

  # Two products can have the same name in one language.
  def by_kind(pieces) = pieces.group_by { it.is_a?(Booking::Product) ? it.rate_id : it.category }.values.map { [kind_of_piece(it.first), it] }

  # The block says what each piece costs, or nil.
  def pieces_in_words(pieces)
    by_kind(pieces).map do |label, alike|
      costs = alike.filter_map { yield it } if block_given?
      "#{label} × #{alike.size}#{": #{yen costs.sum}" if costs.present?}"
    end
  end

  # "Adult (18+) · 2" for the second one, without a name.
  def name_of_piece(piece)
    label = kind_of_piece(piece)
    return label if piece.is_a?(Booking::Product)

    alike = piece.booking.attendees.select { it.category == piece.category }
    (alike.size > 1) ? t("bookings.details.person", band: label, number: alike.index(piece) + 1) : label
  end

  def name_of_guest(piece) = [name_of_piece(piece), (piece.name if piece.is_a?(Attendee))].compact_blank.join(": ")

  # Only for the page of the booking: neither a mail nor the page to pay names a child.
  def who_is_coming(booking)
    children = booking.pieces.grep(Attendee).select(&:child_id).map(&:name)
    {t("bookings.details.who") => [booking.name, booking.email_address, booking.phone].compact, t("bookings.details.children") => children}.compact_blank
  end

  # What the law wants on the screen whose button completes the order, and what the mail repeats. Each row is a
  # label with its lines. ways are those that the person can still choose.
  def booking_rows(booking, ways: booking.ways_on_offer)
    price = booking.price_now
    rows = {what: what_is_booked(booking, price), code: [booking.ticket_code&.code].compact, when: when_and_where(booking.activity)}.compact_blank
    if price&.positive?
      rows[:total] = [yen(price)]
      rows[:payment] = booking.confirmed? ? how_it_was_paid(booking) : booking_payment_in_words(booking, ways)
    end
    rows[:closing] = [l(booking.activity.sign_up_ends_at, format: :long)] unless booking.confirmed?
    rows[:minimum] = [course_minimum(booking.activity)] if booking.activity.goes_ahead_state
    rows[:cancelling] = [cancelling_rule(booking.activity, price)]
    rows[:returns] = [t("bookings.details.returns_rule")] if booking.pieces.any?(Booking::Product)
    rows.transform_keys { t(it, scope: "bookings.details") }
  end

  def when_and_where(activity) = [activity_times(activity), *activity.venue&.then { [it.name, it.address] }]

  def way_to_pay_in_words(way, booking)
    return t(way, scope: "bookings.details.ways") unless way == Activity::Places::ONLINE

    online_in_words booking.price_now
  end

  def online_in_words(amount) = t("bookings.details.ways.online", ways: Payment.kinds_for(amount).map { t(it, scope: "bookings.details.kinds") }.join(t("support.array.words_connector")))

  def paid_in_words(payment)
    [t(payment.way, scope: "bookings.details.paid_with"), t("bookings.details.paid", amount: yen(payment.amount), time: l(payment.by_hand? ? payment.received_at.to_date : payment.received_at, format: :long))]
  end

  # The page of one of the legal texts, or nil while nobody can open it.
  def legal_path(purpose) = LegalText.of(purpose).then { page_of(it) if part_on?(:public_site) && it.edition_for(I18n.locale) }

  private

  def kind_of_piece(piece) = piece.is_a?(Booking::Product) ? piece.rate.name : t(piece.category, scope: "public.activities.rates")

  def what_is_booked(booking, price)
    booked = pieces_in_words(booking.pieces) { booking.cost_of it if price&.positive? }
    gone = booking.confirmed? ? [] : booking.products.select(&:cancelled_at)
    booked + by_kind(gone).map { |label, alike| "#{label} × #{alike.size}: #{t("open.places.form.sold_out")}" }
  end

  # For a mail without HTML: strip_tags would run the lines of a bank account together.
  def on_lines(html) = html && ActionText::Fragment.wrap(html).to_plain_text

  def booking_payment_in_words(booking, ways)
    online, later = ways.partition { it == Activity::Places::ONLINE }
    [*online.flat_map { [way_to_pay_in_words(it, booking), t("bookings.details.paid_at_once")] },
      *([later.map { way_to_pay_in_words it, booking }.join(" / "), pay_by(booking)] if later.any?),
      *(t("bookings.details.account_comes") if later.include?("transfer"))]
  end

  def how_it_was_paid(booking)
    return [(way_to_pay_in_words(booking.way_to_pay, booking) if booking.way_to_pay), pay_by(booking)].compact unless (payment = booking.last_payment)

    paid_in_words payment
  end

  def pay_by(booking) = t("bookings.details.pay_by", time: l(booking.pay_by, format: :long))

  def cancelling_rule(activity, price)
    return t("bookings.details.rule_free") unless price&.positive?

    t activity.refund_ends_at.future? ? "rule_before" : "rule_after", scope: "bookings.details", time: l(activity.refund_ends_at, format: :long)
  end
end
