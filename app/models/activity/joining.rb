# Makes one activity of two that are the same. The kept one was created here, and the other came from the old site with
# its text, its addresses and who had signed up. What the kept one says stays, and the other fills in what it lacks.
# The page keeps the address that visitors know.
class Activity::Joining
  FILLED_IN = %w[most_adults most_infants most_minors pay_until places poster_id refund_until responsible_id second_responsible_id
    series_id sign_up_closes_at sign_up_opens_at term_id venue_id]
  # The pairs go with the other activity. The rest has a rule of its own below.
  BY_RULE = %i[activity_pairs addresses current_editions editions live_editions pairs_as_old]
  # Those of which a record has one of each, by this column, or by each of these.
  ONE_OF_EACH = {photo_checks: %i[photo_id video], text_readings: :language, translation_requests: :language}

  def self.moved = Activity.reflect_on_all_associations(:has_many).reject(&:through_reflection?).map(&:name) - BY_RULE

  def initialize(kept, other)
    raise ArgumentError, "An activity is not joined with itself" if kept == other

    @kept, @other = kept, other
  end

  # False when somebody has worked on both, and one of the two would be lost.
  def call
    Activity.transaction do
      [@kept, @other].sort_by(&:id).each(&:lock!)
      next false if both_worked_on?

      tags = [@kept, @other].flat_map(&:purge_tags)
      paths = [@kept, @other].filter_map(&:path)
      was_public = !@kept.announced_at.nil?
      expected = [@kept, @other].reject(&:cancelled?).any? { it.bookings.where(state: %w[confirmed waiting]).exists? || GuestNotice.families_hear?(it, "cancellation") }
      put_hidden_texts_away if was_public && @other.hidden_at
      join_texts
      join_addresses keep_ours: was_public
      move_what_belongs_to_it
      keep_what_is_real
      fill_in
      @kept.prepare_cancellation if expected && @kept.cancelled? && !@kept.finished?
      @other.reload.destroy!
      # It has its one of the old site now, and no other is offered to it.
      @kept.activity_pairs.undecided.delete_all
      @kept.reload.follow_bookings
      # Nobody has looked in the photos of one for the guests of the other.
      @kept.album&.hide_those_to_look_at
      @kept.ask_to_look_at_texts
      (paths - [@kept.path]).each { MenuEntry.repoint it, @kept.path } if @kept.path
      @kept.follow_in_menu
      EdgePurge.ask tags
      true
    end
  end

  private

  def both_worked_on?
    [@kept, @other].all?(&:recap) || [@kept, @other].all? { it.rates.any? } || @kept.social_posts.map(&:phase).intersect?(@other.social_posts.map(&:phase))
  end

  # A text of ours stays, also over one of the other in the same place, which a member can then choose.
  def join_texts
    ours = @kept.current_editions.to_a
    @other.current_editions.to_a.each do |edition|
      next unless ours.any? { [it.language, it.state] == [edition.language, edition.state] }

      offer edition
      edition.live? ? edition.update_columns(state: "archived") : edition.discard
    end
    Edition.where(owner: @other).update_all owner_id: @kept.id, updated_at: Time.current
  end

  # What the board has hidden does not appear because the other one is public. A member can still choose it.
  def put_hidden_texts_away
    @other.live_editions.to_a.each do |edition|
      offer edition
      edition.update_columns state: "archived"
    end
    @other.album&.withdraw
    @other.reload
  end

  def offer(edition)
    edition.load_texts
    @other.imported_records.wix.where(language: edition.language).order(:id).last&.update! theirs: edition.contents_with(edition.texts)
  end

  def join_addresses(keep_ours:)
    current = @other.current_address
    if current && keep_ours then current.update_columns(kind: "former")
    elsif current then @kept.addresses.current.destroy_all
    end
    Address.where(owner: @other).update_all owner_id: @kept.id, updated_at: Time.current
  end

  # Without callbacks, because nothing has changed for whoever signed up or wrote an expense.
  def move_what_belongs_to_it
    # Two that wait to be approved would say the same.
    @other.guest_notices.undecided.where(kind: @kept.guest_notices.undecided.where.not(kind: "message").select(:kind)).destroy_all
    @other.tasks.undone.where(kind: @kept.tasks.undone.where.not(kind: nil).select(:kind)).destroy_all
    join_ticket_codes
    self.class.moved.each do |name|
      association = Activity.reflect_on_association(name)
      ours, theirs = [@kept, @other].map { association.klass.where(association.foreign_key => it.id, **(association.type ? {association.type => "Activity"} : {})) }
      Array(ONE_OF_EACH[name]).each { |column| theirs.where(column => ours.where.not(column => nil).select(column)).destroy_all }
      theirs.update_all association.foreign_key => @kept.id
    end
    Recap.where(activity: @other).update_all activity_id: @kept.id
    Block::ActivityCard.where("settings ->> 'activity_id' = ?", @other.id).find_each { it.update_columns settings: it.settings.merge("activity_id" => @kept.id) }
    move_gallery
    move_folder
    @other.grant_sample&.update_columns activity_id: @kept.id unless @kept.grant_sample
    @kept.reload
  end

  # Ours says what it costs and how often, and whoever has used the other one has used it.
  def join_ticket_codes
    @other.ticket_codes.where(code: @kept.ticket_codes.select(:code)).find_each do |code|
      code.attendees.update_all ticket_code_id: @kept.ticket_codes.find_by!(code: code.code).id, updated_at: Time.current
      code.destroy!
    end
  end

  def move_gallery
    return unless @other.album

    @kept.album ? @kept.album.take_in(@other.album) : @other.album.update!(activity: @kept)
  end

  # Of two that are in Drive both stay there, each with the photos that it got, and the board can put them together. In
  # one that was never made the photos would wait for ever.
  def move_folder
    return unless (folder = @other.drive_folder)

    if @kept.drive_folder.nil? then folder.update_columns activity_id: @kept.id
    elsif folder.drive_id.nil? then folder.photo_uploads.update_all folder_id: @kept.drive_folder.id, updated_at: Time.current
    end
  end

  # One that was invented and is joined with a real one is real, with the things that it has one of and its receipts. The
  # rest keeps its own mark. Before the notice to the guests is written, which takes the mark of the activity.
  def keep_what_is_real
    return if @kept.test_data && @other.test_data

    [@kept, *Activity.find(@kept.id).then { [it.album, it.drive_folder, it.grant_sample] }].compact.each { it.update_columns test_data: false }
    @kept.expenses.where(test_data: true).find_each(&:keep_for_good)
  end

  def fill_in
    moved_at = [@kept, @other].filter_map(&:moved_at).max
    known = [@kept, @other].select(&:announced_at).map { GuestNotice::Facts.of(it) }
    take_hours if whole_day?(@kept) && !whole_day?(@other) && @kept.starts_at.to_date == @other.starts_at.to_date
    @kept.assign_attributes @other.slice(*FILLED_IN).reject { |name, value| value.nil? || !@kept[name].nil? }
    keep_dates_within_hours
    @kept.kind_name = @other.kind_name if @other.has_page? && !@kept.has_page?
    @kept.hidden_at = @other.hidden_at if @kept.announced_at.nil?
    @kept.announced_at = [@kept, @other].filter_map(&:announced_at).min
    @kept.assign_attributes cancelled_at: @other.cancelled_at, cancelled_by: @other.cancelled_by unless @kept.cancelled?
    @kept.phase = furthest_phase
    @kept.guests_know = true
    @kept.save!
    # That a place was missing is no move.
    now = GuestNotice::Facts.of(@kept)
    before = known.find { !it.same_time?(now) || (it.venue_id && !it.same_place?(now)) }
    before ? @kept.changed_from(before) : @kept.update_columns(moved_at:)
  end

  # The dates of one can be too late for the hours of the other, and its sign-up can close before that of the other opens.
  def keep_dates_within_hours
    {pay_until: @kept.starts_at, refund_until: @kept.starts_at, sign_up_closes_at: @kept.ends_at}.each { |name, last| @kept[name] = [@kept[name], last].min if @kept[name] }
    return unless @kept.sign_up_opens_at&.>=(@kept.sign_up_ends_at)

    only_opened = @kept.sign_up_opens_at_was && !@kept.sign_up_closes_at_was
    @kept[only_opened ? :sign_up_closes_at : :sign_up_opens_at] = nil
  end

  # As the sheet has those whose hours nobody has written.
  def whole_day?(activity) = activity.starts_at == activity.starts_at.beginning_of_day && activity.ends_at == activity.starts_at.end_of_day.beginning_of_minute

  def take_hours
    @kept.assign_attributes @other.slice(:starts_at, :ends_at)
    @kept.imported_records.where.not(notes: nil).find_each { |row| row.update! notes: row.notes.reject { it["reason"] == "hours_missing" }.presence }
  end

  def furthest_phase
    phases = Activity::Phase::NEXT.keys
    phase = [@kept, @other].map(&:phase).max_by { phases.index it }
    phase = "save_the_date" if phase == "recap" && !@kept.finished?
    phase = "save_the_date" if phase == "details" && @kept.kind.price_needed? && @kept.rates.none?
    phase
  end
end
