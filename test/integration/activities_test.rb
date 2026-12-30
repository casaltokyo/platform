require "test_helper"
require "support/query_count"

class ActivitiesTest < ActionDispatch::IntegrationTest
  include QueryCount

  setup { @activity = activities(:chestnuts) }

  test "the page of an activity says when, where and how much, in each language" do
    {"/activitats/castanyada-2126" => ["Castanyada", "divendres, 1 de novembre de 2126, 16:00 – 22:00", "Sala del Parc", "Estació més propera: Reimachi", "A la sortida nord.", [["Adult (18+)", "3.000 ¥"], ["Menor (6-17)", "1.500 ¥"], ["Infant (0-5)", "Gratuït"], ["Davantal", "1.200 ¥"]]],
     "/ja/activitats/castanyada-2126" => ["焼き栗の会", "2126年11月1日(金) 16:00〜22:00", "公園ホール", "最寄り駅：例町駅", "北口の改札前。", [["大人（18歳以上）", "3,000円"], ["子ども（6〜17歳）", "1,500円"], ["幼児（5歳以下）", "無料"], ["エプロン", "1,200円"]]]}.each do |path, (title, time, venue, station, meeting_point, prices)|
      get path
      assert_response :success
      assert_select "h1", title
      [time, venue, station, meeting_point].each { |words| assert_select "main p", words }
      assert_select "address[lang=ja]", venues(:hall).address
      assert_equal prices, css_select("tbody tr").map { |row| row.css("th, td").map { it.text.strip } }
      assert_select "article img[src*=poster]"
    end
    assert_equal ["www.google.com", "maps.apple.com"], css_select("[aria-labelledby=when] a").map { URI(it["href"]).host }
    assert_select "main", {text: /25/, count: 0}
  end

  test "an activity of several days says both, in each language" do
    @activity.update! ends_at: "2126-11-03T13:00"
    {"" => "divendres, 1 de novembre de 2126, 16:00 – diumenge, 3 de novembre de 2126, 13:00", "/ja" => "2126年11月1日(金) 16:00〜2126年11月3日(日) 13:00"}.each do |language, words|
      get "#{language}/activitats/castanyada-2126"
      assert_select "main p", words
    end
  end

  test "the page says how the sign-up is, and has a place for its form" do
    {nil => "La inscripció està oberta. Es tanca el dimarts, 29 d'octubre de 2126, 23:59.", {sign_up_opens_at: "2126-10-01T10:00"} => "La inscripció s'obre el dimarts, 1 d'octubre de 2126, 10:00.",
     {sign_up_opens_at: nil} => "La data d'inscripció encara no està decidida.", {sign_up_closes_at: 1.day.ago} => "La inscripció està tancada."}.each do |change, words|
      @activity.reload.update! change if change
      get "/activitats/castanyada-2126"
      assert_select "header p", words
      assert_select "#inscripcio p", words
      assert_select "#inscripcio turbo-frame[loading=lazy][src='/activitats/castanyada-2126/inscripcio'] a[data-turbo-frame=_top]", change ? 0 : 1
      assert_select "form", count: 0
    end
  end

  test "whoever cannot finish the form is sent to the mail" do
    by_mail = -> do
      get "/activitats/castanyada-2126"
      assert_select "#inscripcio a[href='mailto:info@casal.tokyo']"
      assert_select "#inscripcio turbo-frame", 0
    end
    Part.where(name: Part::PAID_ONLINE).find_each(&:switch_off)
    parts(:sign_ups).switch_off
    by_mail.call
    parts(:sign_ups).switch_on
    @activity.update! pay_later: []
    by_mail.call
    @activity.update! pay_later: %w[cash]
    withdrawn = ->(purpose, &check) do
      both = editions(:"#{purpose}_ca", :"#{purpose}_ja")
      both.each { it.update_columns state: "archived" }
      check.call
      both.each { it.update_columns state: "live" }
    end
    here = -> do
      get "/activitats/castanyada-2126"
      assert_select "#inscripcio turbo-frame"
    end
    %i[privacy data_abroad confirmation_by_email contact_phone issuer].each { withdrawn.call(it, &by_mail) }
    withdrawn.call(:bank_account, &here)
    @activity.update! pay_later: %w[cash transfer]
    withdrawn.call(:bank_account, &by_mail)

    @activity.rates.each { it.update! price: 0 }
    %i[confirmation_by_email bank_account issuer].each { withdrawn.call(it, &here) }
    withdrawn.call(:contact_phone, &by_mail)
    @activity.update! pay_later: []
    here.call
  end

  test "the page says whether there are places, and never how many" do
    @activity.update_columns sign_up_closes_at: nil
    {"places" => "Hi ha places.", "few" => "Queden poques places.", "none" => "No queden places. Et pots apuntar a la llista d'espera."}.each do |availability, words|
      @activity.update_columns availability: availability
      get "/activitats/castanyada-2126"
      assert_select "#inscripcio p", words
      assert_select "#inscripcio", text: /25/, count: 0
    end
  end

  test "at midnight after the last day of the sign-up the page says that it is closed" do
    thursday = Time.zone.local(2027, 6, 10, 23, 59)
    @activity.update! starts_at: thursday + 3.days, ends_at: thursday + 4.days, sign_up_closes_at: thursday
    travel_to thursday - 1.minute
    get "/activitats/castanyada-2126"
    assert_select "#inscripcio", /està oberta/

    travel_to Time.zone.local(2027, 6, 11)
    get "/activitats/castanyada-2126"
    assert_select "#inscripcio", /està tancada/
    get "/ja/activitats/castanyada-2126"
    assert_select "#inscripcio", /受付は終了しました/
  end

  test "a cancelled, a finished and an announced activity say so, without prices or sign-up" do
    @activity.cancel(by: members(:anna))
    {"/activitats/castanyada-2126" => "Aquesta activitat s'ha anul·lat.", "/activitats/passejada-2026" => "Aquesta activitat ja s'ha acabat."}.each do |path, words|
      get path
      assert_select "article header p", words
      assert_select "#inscripcio, table", count: 0
    end
    get "/activitats/sopar-2126"
    assert_select "article header p", /Reserva't el dia!/
    assert_select "article p", "L'activitat és gratuïta."
  end

  test "a tentative activity is on no public page, list or feed" do
    paths = %w[/ /activitats /activitats/pagina/2 /blog /calendari /calendari.ics /qui-som /sitemap.xml].flat_map { [it, ("/ja#{it}".chomp("/") unless it.end_with?("xml"))] }.compact
    paths.each do |path|
      get path
      assert_response :success, path
      assert_no_match(/sorpresa|サプライズ/, response.body, path)
    end
    %w[/activitats/sorpresa-2126 /ja/activitats/sorpresa-2126].each do |path|
      get path
      assert_response :not_found
    end

    activities(:secret).enter("save_the_date", by: members(:anna))
    %w[/activitats /calendari /calendari.ics /qui-som /sitemap.xml /activitats/sorpresa-2126].each do |path|
      get path
      assert_match(/sorpresa/, response.body, path)
    end
  end

  test "the list has the next ones, and then those that have finished, a dozen on each page" do
    get "/activitats"
    assert_equal [["Castanyada", "El cos i els castells", "Sopar de germanor"], 12], [titles("upcoming"), titles("past").size]
    assert_equal "Passejada d'hivern", titles("past").first

    get "/activitats/pagina/2"
    assert_equal ["Passejada 0"], titles("past")
    assert_select "#upcoming", count: 0
    get "/activitats/pagina/3"
    assert_response :not_found

    get "/ja/activitats"
    assert_equal ["焼き栗の会", "体と人間の塔"], titles("upcoming")
  end

  test "the next activity that goes ahead comes first, with its day and how its sign-up is" do
    {"" => ["divendres, 1 de novembre", "16:00 – 22:00", "Inscripció oberta"], "/ja" => ["11月1日(金)", "16:00〜22:00", "お申し込み受付中"]}.each do |language, (day, hours, state)|
      get "#{language}/activitats"
      assert_select "[aria-labelledby=upcoming] li:first-child" do
        assert_select "time[datetime='2126-11-01']", /#{Regexp.escape day}/
        [hours, state].each { |words| assert_select "span", words }
      end
    end

    @activity.cancel(by: members(:anna))
    get "/activitats"
    assert_equal ["El cos i els castells", "Castanyada", "Sopar de germanor"], titles("upcoming")
  end

  test "an activity that has begun leaves the first place to the next one, and is among the others until it ends" do
    @activity.update! kind_name: "course", starts_at: 1.week.from_now, ends_at: 10.weeks.from_now, sign_up_closes_at: 1.day.from_now
    get "/activitats"
    assert_equal "Castanyada", titles("upcoming").first

    travel_to @activity.starts_at
    get "/activitats"
    assert_equal ["El cos i els castells", "Castanyada", "Sopar de germanor"], titles("upcoming")

    Activity.where.not(id: @activity).update_all hidden_at: Time.current
    get "/activitats"
    assert_equal ["Castanyada"], titles("upcoming")
    assert_select "#upcoming + ul .col-span-full", count: 0
  end

  test "a cancelled activity stays among the next ones and says so, and is not among the past ones" do
    @activity.cancel(by: members(:anna))
    get "/activitats"
    assert_select "[aria-labelledby=upcoming] li", /Castanyada.*s'ha anul·lat/m
    get "/qui-som"
    assert_select "article", {text: /Castanyada/, count: 0}

    travel_to @activity.ends_at
    get "/activitats"
    assert_not_includes titles("upcoming") + titles("past"), "Castanyada"
  end

  test "an empty list says so" do
    Activity.update_all hidden_at: Time.current
    get "/ja/activitats"
    assert_select "main p", "現在ご案内しているイベントはありません。"
    get "/qui-som"
    assert_select "article p", "Ara mateix no hi ha cap activitat anunciada en català."
  end

  test "the lists ask the database the same number of times for few activities and for many" do
    Activity.past.update_all venue_id: venues(:hall).id, poster_id: photos(:poster).id
    get "/activitats"
    many = queries { get "/activitats" }
    Activity.where.not(id: activities(:chestnuts, :walk)).update_all hidden_at: Time.current
    assert_equal queries { get "/activitats" }, many
  end

  test "an activity without a Japanese text shows the Catalan one, with what the record says in Japanese" do
    get "/ja/activitats/sopar-2126"

    assert_select "h1[lang=ca]", "Sopar de germanor"
    assert_select "main p[role=note]", /日本語版はまだありません/
    assert_select "main p", "2126年12月5日(木) 18:00〜21:00"
  end

  test "changing the Catalan text leaves the Japanese one public and behind, and a new price is on both at once" do
    @activity.save_draft("ca", seen: @activity.newest_edition("ca").mark, by: members(:anna), title: "Castanyada i vi", blocks: []).publish(by: members(:anna))
    assert_predicate @activity.reload.live_edition("ja"), :outdated?
    get "/ja/activitats/castanyada-2126"
    assert_select "h1", "焼き栗の会"

    tags = %w[/activitats/castanyada-2126 /ja/activitats/castanyada-2126].map { |path| get(path) && response.headers["cache-tag"].split(",") }
    EdgePurge.delete_all
    rates(:chestnuts_adult).update! price: 3500
    purged = EdgePurge.pluck(:tag).map { "t-#{it}" }
    assert_equal [true, true], tags.map { it.intersect? purged }
    {"/activitats/castanyada-2126" => "3.500 ¥", "/ja/activitats/castanyada-2126" => "3,500円"}.each do |path, price|
      get path
      assert_select "tbody td", price
    end
  end

  test "a page is purged when its venue, its poster or its phase changes" do
    get "/activitats/castanyada-2126"
    tags = response.headers["cache-tag"].split(",")
    [-> { venues(:hall).update! station_ca: "Una altra" }, -> { photos(:poster).web_versions.first.update! width: 1 }, -> { @activity.cancel by: members(:anna) }].each do |change|
      EdgePurge.delete_all
      change.call
      assert tags.intersect?(EdgePurge.pluck(:tag).map { "t-#{it}" })
    end
  end

  test "the page is shared with its poster and its own address, and a preview is not" do
    get "/activitats/castanyada-2126"
    assert_match(/poster-social\.jpg\z/, css_select("meta[property='og:image']").sole["content"])
    assert_equal ["http://www.example.com/activitats/castanyada-2126"], css_select("[aria-labelledby=share] a").map { URI.decode_www_form(URI(it["href"]).query).first.last }.uniq

    sign_in members(:anna)
    get activity_preview_path(activity_id: activities(:secret))
    assert_select "h1", "Una sorpresa"
    assert_select "[aria-labelledby=share]", count: 0
  end

  test "while the part is off, its pages are not there and nothing leads to them" do
    @activity.add_short_address "/castanyes"
    get "/castanyes"
    assert_redirected_to "/activitats/castanyada-2126"
    get "/"
    assert_select "header a[href='/activitats']"
    parts(:activities).switch_off
    %w[/activitats /activitats/castanyada-2126 /castanyes].each do |path|
      get path
      assert_response :not_found
    end
    %w[/ /qui-som /sitemap.xml].each do |path|
      get path
      assert_response :success
      assert_no_match(/\/activitats/, response.body, path)
    end
  end

  test "the posters of a new home page are the next activities, and then the newest posts" do
    FirstContent.write_home
    get "/"
    assert_equal ["Castanyada", "El cos i els castells", "Sopar de germanor", "Calçotada", "Taller de cuina", "Trobada 11", "Trobada 10", "Trobada 9"], posters
    get "/ja"
    assert_equal ["焼き栗の会", "体と人間の塔", "カルソッツパーティー"], posters.first(3)

    activities(:dinner).cancel by: members(:anna)
    get "/"
    assert_equal ["Castanyada", "El cos i els castells", "Calçotada", 8], [*posters.first(3), posters.size]

    parts(:activities).switch_off
    get "/"
    assert_equal ["Calçotada", "Taller de cuina", 8], [*posters.first(2), posters.size]
  end

  test "the posters are activities alone when there are enough" do
    copies = Array.new(8) { |number| @activity.duplicate(by: members(:anna), starts_at: @activity.starts_at + (number + 1).days).tap { it.enter "save_the_date", by: members(:anna) } }
    FirstContent.write_home
    get "/"
    assert_equal ["Castanyada"] * 8, posters
    assert_equal [@activity, *copies.first(7)].map(&:path), first_grid.css("a").pluck("href")
  end

  test "a poster says in a few words how far its activity is, and only among the posts or for the next one" do
    FirstContent.write_home
    state = -> {
      get "/"
      first_grid.at_css("li:first-child a > span > span:last-child").text
    }
    assert_equal "Inscripció oberta", state.call
    {{sign_up_closes_at: 1.hour.ago} => "Inscripció tancada", {sign_up_opens_at: Time.zone.local(2126, 3, 1, 10), sign_up_closes_at: nil} => "Inscripció a partir del dia 1 de març de 2126",
     {sign_up_opens_at: nil} => "Inscripció encara sense data", {phase: "save_the_date"} => "Data anunciada"}.each do |change, words|
      @activity.update! change
      assert_equal words, state.call
    end
    @activity.rates.destroy_all
    @activity.reload.update! kind_name: "free", phase: "details", needs_sign_up: false
    assert_equal "No cal inscripció", state.call

    assert_select ".band li a[href='/activitats/castanyada-2126']"
    assert_select ".band li", {text: /No cal inscripció/, count: 0}
    get "/activitats"
    assert_select "#upcoming + ul li:first-child a[href='/activitats/castanyada-2126']", /No cal inscripció/
    assert_select "#upcoming + ul li:not(:first-child)", 2
    assert_select "#upcoming + ul li:not(:first-child)", {text: /Data anunciada/, count: 0}
  end

  test "a new home page has the section of the next activities, and not while their part is off" do
    FirstContent.write_home
    get "/"
    assert_select ".band h2", "Properes activitats"
    assert_select ".band li a[href='/activitats/castanyada-2126']"
    get "/ja"
    assert_select ".band h2", "開催カレンダー"

    parts(:activities).switch_off
    get "/"
    assert_select ".band h2", "Classes de català"
    assert_select ".band h2", {text: "Properes activitats", count: 0}
  end

  private

  def first_grid = css_select("main ul.grid").first

  def posters = first_grid.css("a span.font-bold:first-child").map(&:text)

  def titles(section) = css_select("[aria-labelledby=#{section}] li a span.font-bold:first-child").map(&:text)
end
