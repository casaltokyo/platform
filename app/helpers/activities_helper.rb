module ActivitiesHelper
  def activity_times(activity, from_format: :default)
    from, to = activity.starts_at, activity.ends_at
    t "public.activities.from_to", from: l(from, format: from_format), to: l(to, format: (from.to_date == to.to_date) ? :hour : :default)
  end

  def activity_in_one_line(activity)
    from, to = activity.starts_at, activity.ends_at
    several_days = from.to_date != to.to_date
    day = l(from.to_date, format: :weekday)
    day = t("public.activities.from_to", from: day, to: l(to.to_date, format: :weekday)) if several_days
    hours = several_days ? l(from, format: :hour) : t("public.activities.from_to", from: l(from, format: :hour), to: l(to, format: :hour))

    [day, (hours unless activity.save_the_date?), activity.venue&.name].compact.join(" | ")
  end

  # One sentence about how it is. The page may have been stored hours ago, so it says no "today" and no
  # "in 3 days".
  def activity_status(activity)
    return t("public.activities.status.cancelled") if activity.cancelled?
    return t("public.activities.status.finished") if activity.finished?
    return t("public.activities.status.save_the_date") if activity.save_the_date?

    sign_up_status(activity)
  end

  def sign_up_status(activity)
    time = {upcoming: activity.sign_up_opens_at, open: activity.sign_up_ends_at}[activity.sign_up_state]
    t activity.sign_up_state, scope: "public.activities.sign_up", time: time && l(time, format: :default)
  end

  def course_minimum(activity)
    state = activity.goes_ahead_state or return
    state = :to_be_decided_free if state == :to_be_decided && !activity.priced?
    t state, scope: "public.activities.course", count: activity.fewest, time: l(activity.decided_at, format: :long)
  end

  # For a card among the posts. It is asked only of what has not finished and is not cancelled.
  def activity_state_in_few_words(activity)
    state = activity.save_the_date? ? "save_the_date" : activity.sign_up_state
    state = activity.availability if state == :open && activity.availability != "places" && sign_up_here?(activity)
    t state, scope: "public.activities.in_few_words", day: activity.sign_up_opens_at && l(activity.sign_up_opens_at.to_date, format: :long)
  end

  def yen(amount) = amount.zero? ? t("public.activities.free") : number_to_currency(amount, unit: t("public.activities.yen"), precision: 0)

  def rate_name(rate) = rate.product? ? rate.name : t(rate.category, scope: "public.activities.rates")

  def share_links(address)
    {"Facebook" => "https://www.facebook.com/sharer/sharer.php?#{{u: address}.to_query}",
     "X" => "https://x.com/intent/post?#{{url: address}.to_query}",
     "LinkedIn" => "https://www.linkedin.com/sharing/share-offsite/?#{{url: address}.to_query}"}
  end

  # For the workspace, in Catalan.

  def kind_label(name) = t(name, scope: "gestio.activities.kinds")

  def kind_name_in_words(name) = kind_label(name)

  def asks_in_words(questions) = questions.map { t(it, scope: "gestio.activities.asks") }.to_sentence
  def bands_without_place_in_words(bands) = bands.map { t(it, scope: "public.activities.rates") }.to_sentence
  def pay_later_in_words(ways) = ways.map { t(it, scope: "gestio.activities.ways_to_pay") }.to_sentence

  def rates_in_words(rates)
    rates.map do |rate|
      name = rate.product? ? "#{rate.name_ca} / #{rate.name_ja}" : rate_name(rate)
      "#{name}: #{yen rate.price}#{" (#{rate.stock})" if rate.stock}"
    end.to_sentence
  end

  # A standing one comes with its grant year.
  def kinds_to_choose(activity)
    Activity::Kind.names { it.dated? && (it.page? || !activity.announced_at || it.name == activity.kind_name) }.map { [kind_label(it), it] }
  end

  def activity_state(activity) = t(state_of(activity), scope: "gestio.activities.states")

  def activity_state_explained(activity)
    state = state_of(activity)
    state = "cancelled_unannounced" if state == "cancelled" && !activity.announced_at
    state = "finished_without_details" if state == "save_the_date" && activity.finished?
    t state, scope: "gestio.activities.states_explained"
  end

  # One field for each age, and one empty product more than there are.
  def rates_to_fill_in(activity)
    products, bands = activity.rates.partition(&:product?)
    [*Rate::AGE_BANDS.map { |band| bands.find { it.category == band } || Rate.new(category: band) }, *products, Rate.new(category: "product")]
  end

  def holiday_note(activity)
    date = activity.starts_at&.to_date or return
    return t("gestio.activities.holidays.unknown", year: date.year) unless Holiday.known?(date)

    holiday = Holiday.on(date)
    safe_join [t("gestio.activities.holidays.holiday", day: l(date, format: :long)), tag.span("(#{holiday.name})", lang: "ja")], " " if holiday
  end

  private

  def state_of(activity)
    return "cancelled" if activity.cancelled?
    return "internal" unless activity.has_page?

    activity.next_phases.include?("recap") ? "finished" : activity.phase
  end
end
