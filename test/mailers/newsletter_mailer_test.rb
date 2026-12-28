require "test_helper"

class NewsletterMailerTest < ActiveSupport::TestCase
  setup do
    @issue, @anna = newsletter_issues(:autumn), members(:anna)
  end

  test "each language has its own mail, with the activity in it" do
    ca, ja = mail("ca"), mail("ja")

    assert_equal ["Butlletí de tardor", "秋のニュースレター"], [ca.subject, ja.subject]
    card = page(ca).at_css("h3").parent
    assert_equal ["dv., 1 de nov. | 16:00 – 22:00 | #{venues(:hall).name(:ca)}", "Farem castanyes i panellets.", "Més informació"], card.css("p").map { it.text.squish }
    assert_equal ["http://example.com/activitats/castanyada-2126"], card.css("a").pluck("href").uniq
    assert_equal ["焼き栗の会", "http://example.com/ja/activitats/castanyada-2126"], page(ja).at_css("h3 a").then { [it.text, it["href"]] }
    assert_equal %w[ca ja], [ca, ja].map { page(it).at_css("html")["lang"] }
  end

  test "whoever has not said a language gets both in one mail, the Catalan first" do
    both = mail("ca", "ja")

    assert_equal "Butlletí de tardor / 秋のニュースレター", both.subject
    assert_equal ["Butlletí de tardor", "秋のニュースレター"], page(both).css("h1").map { it.text.strip }
    assert_match(/Aquest correu és en català i en japonès.*カタルーニャ語と日本語/m, page(both).text)
    assert_no_match(/Aquest correu és en català/, page(mail("ca")).text)
    assert_operator plain(both).index("Castanyada"), :<, plain(both).index("焼き栗の会")
  end

  test "every address in it is whole, and those of the site are in the language of the text" do
    draft [{kind: "text", body: "<p><a href='/qui-som'>Nosaltres</a> <a href='mailto:hola@example.com'>Correu</a></p>"},
      {kind: "picture", photo_id: photos(:hill).id, caption: "El turó", link: "/blog"}, {kind: "button", label: "Vine", link: "/contacte", colour: "yellow"}], "ja"
    mail = mail("ja")

    links = page(mail).css("a").pluck("href")
    assert_empty links.reject { it.match?(%r{\A(http://example\.com/|mailto:)}) }
    %w[/ja/qui-som /ja/blog /ja/contacte].each { assert_includes links, "http://example.com#{it}" }
    assert_equal ["http://example.com/logo-correu.png", photo_address], page(mail).css("img").pluck("src")
    assert_path_exists Rails.public_path.join("logo-correu.png")
    %w[/ja/qui-som /ja/blog /ja/contacte].each { assert_includes plain(mail), "http://example.com#{it}" }
    assert_includes plain(mail), "hola@example.com"
  end

  test "an issue ends with the way to choose and the one to leave its subject" do
    links = page(mail("ca")).css("a").pluck("href")

    assert_includes links, "http://example.com/butlleti/temes?secret=abc"
    assert_includes links, "http://example.com/butlleti/baixa?secret=abc&subject=activities"
    assert_includes page(mail("ca")).text, "Reps aquest correu perquè ets a la llista del Casal: Activitats."
    assert_includes plain(mail("ca")), "http://example.com/butlleti/baixa?secret=abc&subject=activities"
  end

  test "the first one has two buttons, and its way out leaves everything" do
    NewsletterIssue.write_welcome
    @issue = NewsletterIssue.welcome.sole
    mail = mail("ca")

    buttons = page(mail).css("td.quiet-button a, td.strong-button a").to_h { [it.text.strip, it["href"]] }
    assert_equal({"Tria què vols rebre" => "http://example.com/butlleti/temes?secret=abc", "No vull rebre res més" => "http://example.com/butlleti/baixa?secret=abc"}, buttons)
    assert_includes plain(mail), "http://example.com/butlleti/baixa?secret=abc\n"
    [page(mail).text, plain(mail)].each { assert_no_match(/Reps aquest correu perquè/, it) }
  end

  test "one that has only a date says so, without hours" do
    draft [{kind: "activity_card", activity_id: activities(:dinner).id}], "ca"

    assert_equal ["dj., 5 de des.", "Reserva't el dia! Els detalls, més endavant.", "Més informació"], page(mail("ca")).at_css("h3").parent.css("p").map { it.text.squish }
  end

  test "what another group asked us to spread leads to its own address, or to the page that has it" do
    concert = announcements(:concert)
    {"ca" => ["Cor Inventat · Fins al 5 de desembre de 2126", "Concert de Nadal", "Cantarem cançons de Nadal. L'entrada és lliure.", "/comunitat"],
     "ja" => ["Cor Inventat · 2126年12月5日(木)まで", "クリスマスコンサート", "クリスマスの歌を歌います。入場は無料です。", "/ja/comunitat"]}.each do |language, (line, title, sentences, path)|
      ["https://example.com/concert", nil].each do |link|
        concert.update_columns(link:)
        draft [{kind: "announcement_card", announcement_id: concert.id}], language
        mail = mail(language)
        card = page(mail).at_css("h3").parent
        assert_equal [line, sentences], card.css("p").first(2).map { it.text.squish }
        assert_equal [link || "http://example.com#{path}"], card.css("a").pluck("href").uniq
        [line, title, sentences, link || "http://example.com#{path}\n"].each { assert_includes plain(mail), it }
      end
    end
  end

  test "an approved text leaves out an announcement that is not on the page any more" do
    draft([{kind: "text", body: "<p>Hola!</p>"}, {kind: "announcement_card", announcement_id: announcements(:concert).id}], "ca").publish by: @anna
    assert_includes plain(mail("ca")), "Concert de Nadal"
    announcements(:concert).take_off
    [page(mail("ca")).text, plain(mail("ca"))].each do |text|
      assert_includes text, "Hola!"
      assert_not_includes text, "Concert de Nadal"
    end
  end

  test "one of several days says the first and the last, and the hour when it begins" do
    activities(:chestnuts).update_columns ends_at: "2126-11-03 13:00"

    assert_equal "dv., 1 de nov. – dg., 3 de nov. | 16:00 | #{venues(:hall).name(:ca)}", page(mail("ca")).at_css("h3").parent.at_css("p").text.squish
  end

  test "the colours and sizes of the site hold in the mail" do
    draft [{kind: "text", body: "<p><mark>Nou</mark></p>"}, *%w[wide medium small].map { {kind: "picture", photo_id: photos(:hill).id, size: it} },
      *Block::Button::COLOURS.map { {kind: "button", label: it, link: "/contacte", colour: it} }], "ca"
    page = page(mail("ca"))

    assert_equal "background-color:transparent;color:#e21c21", page.at_css("mark")["style"]
    assert_equal %w[536 268 134], page.css("img").pluck("width").last(3)
    assert_equal %w[#000000 #f8b62d #e21c21], page.css("td.strong-button, td.red-button").map { it["style"][/background-color:(#\h+)/, 1] }
  end

  test "a link that leaves out its protocol gets it" do
    draft [{kind: "text", body: "<p><a href='//example.org/festa'>Festa</a></p>"}, {kind: "button", label: "Vine", link: "//example.org/mapa", colour: "yellow"}], "ca"
    mail = mail("ca")

    %w[https://example.org/festa https://example.org/mapa].each do |address|
      assert_includes page(mail).css("a").pluck("href"), address
      assert_includes plain(mail), address
    end
  end

  test "each tag of a text carries its own style, and nothing that is hidden or unsafe is in the mail" do
    draft [{kind: "text", body: "<h2>Un</h2><p>Dos</p><ul><li>Tres</li></ul><table><tbody><tr><td><p>Quatre</p></td></tr></tbody></table><script>x</script>"}, {kind: "text", body: "<p>Amagat</p>", hidden: true}], "ca"
    page = page(mail("ca"))

    %w[h2 li ul].each { |tag| assert page.css(tag).any? { it["style"].present? }, tag }
    assert_equal "margin:0", page.css("td td > p").find { it.text == "Quatre" }["style"]
    assert_empty page.css("script")
    assert_no_match(/Amagat/, page.text)
    assert_no_match(/Amagat/, plain(mail("ca")))
    assert_match(/^- Tres$/, plain(mail("ca")))
  end

  test "the plain text keeps a row of a table in one line, and an item of a list in each" do
    draft [{kind: "text", body: <<~HTML}], "ca"
      <table><tbody><tr><th><p>Qui</p></th><th><p>Preu</p></th></tr><tr><td><p>Adults<br>i joves</p><p>(soci)</p></td><td><p><strong>5.000 ¥</strong></p></td></tr></tbody></table>
      <ul><li>Matí<ul><li>Foc</li><li>Dinar</li></ul></li><li><ul><li>Jocs</li></ul></li></ul>
    HTML

    assert_includes plain(mail("ca")), "Qui Preu\nAdults i joves (soci) 5.000 ¥\n- Matí\n- Foc\n- Dinar\n- Jocs\n"
  end

  test "the plain text begins a line where the page does" do
    draft [{kind: "text", body: "<div>Primera</div><div>Segona<div>Dins</div></div><b>Solta</b><p>Tercera <a href='https://example.org/'>amb<br>enllaç<br></a>i final</p><ul><li><div>Foc</div></li></ul><table><tbody><tr><td><div>Un</div><div>Dos</div></td><td>Tres</td></tr></tbody></table>"}], "ca"

    assert_includes plain(mail("ca")), "Primera\nSegona\nDins\nSolta\nTercera amb\nenllaç (https://example.org/)\ni final\n- Foc\nUn Dos Tres\n"
  end

  test "what a list of mails shows below the subject is what the mail is about" do
    assert_equal "Castanyada / 焼き栗の会", page(mail("ca", "ja")).at_css("body > div").text.strip

    draft [{kind: "text", body: "<p>Hola a tothom. I més.</p>"}], "ca"
    assert_equal "Hola a tothom.", page(mail("ca")).at_css("body > div").text.strip
  end

  test "a button of the text stands where the member chose" do
    draft Block::Button::PLACES.map { {kind: "button", label: it, link: "/contacte", colour: "black", place: it} }, "ca"

    assert_equal [%w[left left], %w[center center]], page(mail("ca")).css("td.strong-button").first(2).map { [it.text.strip, it.ancestors("div").first["align"]] }
  end

  test "the button of a mail program leaves the subject at our own address, in the language of the reader" do
    {%w[ca] => "http://example.com/butlleti/baixa?", %w[ja] => "http://example.com/ja/butlleti/baixa?", %w[ca ja] => "http://example.com/butlleti/baixa?"}.each do |languages, address|
      mail = mail(*languages)
      assert_equal ["<#{address}secret=abc&subject=activities>", "List-Unsubscribe=One-Click"], %w[List-Unsubscribe List-Unsubscribe-Post].map { mail[it].value.sub("subject=activities&secret=abc", "secret=abc&subject=activities") }
    end
  end

  test "Postmark gets the header whole, also with a long secret" do
    mail = NewsletterMailer.issue([@issue.newest_edition("ca")], to: "merce@example.com", secret: "a" * 400)
    header = mail.message.to_postmark_hash["Headers"].find { it["Name"] == "List-Unsubscribe" }["Value"]
    assert_match(/\A<http\S+a{400}\S*>\z/, header)
  end

  test "the address of the association is at the foot, in the writing of each language" do
    latin, japanese = "1-2-3 Reimachi, Mihon-ku, Tokyo", "東京都見本区例町1-2-3"
    {%w[ca] => [true, false], %w[ja] => [false, true], %w[ca ja] => [true, true]}.each do |languages, shown|
      mail = mail(*languages)
      [page(mail).text, plain(mail)].each { |text| assert_equal shown, [latin, japanese].map { text.include? it }, languages }
    end
  end

  private

  def draft(blocks, language) = @issue.save_draft(language, seen: @issue.newest_edition(language).mark, by: @anna, title: "Butlletí", blocks:)

  def mail(*languages) = NewsletterMailer.issue(languages.map { NewsletterIssue.find(@issue.id).newest_edition(it) }, to: "merce@example.com", secret: "abc")
  def page(mail) = Nokogiri::HTML5(mail.html_part.decoded)
  def plain(mail) = mail.text_part.decoded
  def photo_address = "http://example.com#{photos(:hill).address(:social)}"
end
