require "test_helper"
require "support/patufets"
require "integration/edge_cache_test"

# Every address of the site as everybody who can open it. A new one is found without being named here, and fails when it
# shows a child without writing it down.
class EveryLookAtAChildTest < ActionDispatch::IntegrationTest
  include Patufets

  # Who does not want to be in photos, by name alone: nothing there says that somebody is a child.
  NAMES_ALONE = %w[/gestio/negatives-a-les-fotos]

  # The answers, with what tells each of them apart.
  Minor = Data.define(:record, :words) do
    def in?(text) = words.any? { text.include? it }
  end

  setup do
    two_weeks_before_the_session
    @booking = session_confirmed(@pau, @laia)
    @chestnuts = activities(:chestnuts)
    @chestnuts.update! asks: %w[allergies children photos]
    guests = booking(people: [{category: "minor", name: "Aina Convidada", age: 7, allergies: "Llet de cabra", photos_allowed: false}, {category: "adult", name: "Gran Prova", photos_allowed: true}])
    assert guests.take_places, guests.errors.full_messages.to_s
    assert guests.confirm(way_to_pay: "cash", seen: guests.total), guests.errors.full_messages.to_s
    @guests = guests
    @sheets = [@session, @chestnuts].map { |activity| activity.sheet_links.create!(task: Activity::SHEET_TASK, person: "Dolors", expires_at: 1.month.from_now, added_by: members(:anna)) }
    @minors = [@pau, @laia, @nil].map { Minor.new(it, [it.name, it.allergies, *born(it.birth_date)].compact) } + [Minor.new(guests.attendees.find(&:child?), ["Aina Convidada", "Llet de cabra"])]
    Current.reset
  end

  test "whatever shows a child, to a member, a parent or whoever has a link, writes down who and when, and the log has none of it" do
    member = parent = links = nil
    log = everything_logged do
      member = walk(addresses, as: members(:anna))
      parent = walk(addresses.reject { it.start_with? "/gestio" }, as: identities(:merce))
      links = walk(with_secrets, as: nil)
    end

    assert_empty [gestio_family_path(@family), edit_gestio_family_child_path(@family, @pau), gestio_activity_guest_list_path(@chestnuts)] - member, member.to_s
    assert_empty %w[/compte/familia /ja/compte/familia /compte/familia/baixa] - parent, parent.to_s
    assert_empty [*@sheets.map { session_sheet_path(secret: it.secret) }, booking_path(secret: @booking.secret)] - links, links.to_s
    assert_equal ["Dolors"], AccessRecord.where.not(personal_link: nil).map(&:who).uniq

    assert_includes log, "/patufets/llista"
    (secrets + ["Pau Inventat", "Laia Inventada", "Nil Inventat", "Aina Convidada", "Cacauets", "Llet de cabra"]).each { |word| assert_not_includes log, word }
  end

  test "a file of the guests is written down as taken away" do
    sign_in members(:anna)
    AccessRecord.delete_all
    post gestio_activity_guest_export_path(@chestnuts), params: {allergies: "1"}
    assert_response :success
    assert_equal [[@minors.last.record, "Anna Prova", true]], AccessRecord.all.map { [it.attendee, it.who, it.exported] }

    get gestio_activity_guest_list_path(@chestnuts)
    assert_select "#access li", /Anna Prova ha descarregat les dades de Aina Convidada/
  end

  test "a visit to the list writes nothing down about a guest who is no longer on it" do
    guest = @minors.last.record
    AccessRecord.keep [guest], member: members(:anna), identity: nil, personal_link: nil, exported: false
    assert @guests.reload.cancel
    Current.reset
    sign_in members(:anna)
    assert_no_difference(-> { guest.access_records.count }) { get gestio_activity_guest_list_path(@chestnuts) }
    assert_select "#access li", /Anna Prova ha obert les dades de/
    assert_select "#access li", text: /Aina/, count: 0
  end

  private

  def born(date) = [date.iso8601, *%i[ca ja].flat_map { |language| %i[default long].map { I18n.l(date, format: it, locale: language) } }]

  def addresses = SiteAddresses.list(samples: EdgeCacheTest::SAMPLES).map(&:path).uniq - NAMES_ALONE

  def secrets
    merce = identities(:merce)
    [@booking, @guests, *@sheets].map(&:secret) + [merce.family_messages_secret, merce.newsletter_secret, activities(:chestnuts).open_photo_link(by: members(:anna)).secret]
  end

  # Whichever address takes a secret, each secret is tried in it.
  def with_secrets
    addresses.reject { it.start_with? "/gestio" }.product(secrets).map { |path, secret| "#{path}?#{{secret:}.to_query}" }
  end

  # Gives the addresses that showed a child.
  def walk(paths, as:)
    reset!
    sign_in as if as
    paths.select do |path|
      before = AccessRecord.maximum(:id).to_s
      get path
      next if response.body.encoding == Encoding::BINARY

      text = CGI.unescapeHTML(response.body)
      shown = @minors.select { it.in? text }
      written = AccessRecord.where("id > ?", before).to_a
      shown.each { |minor| assert written.any? { minor.record.in? [it.child, it.attendee] }, "#{path} shows #{minor.words.first} and nobody wrote it down" }
      shown.any?
    end
  end

  def everything_logged
    output = StringIO.new
    logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(output, level: :debug))
    Rails.logger.broadcast_to logger
    yield
    output.string
  ensure
    Rails.logger.stop_broadcasting_to logger
  end
end
