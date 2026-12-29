require "test_helper"
require "support/live_site"
require "support/sample_photos"

class LaunchTest < ActiveSupport::TestCase
  include LiveSite
  include SamplePhotos

  test "a site that does all it has to do has no problem" do
    ready { assert_empty problems }
  end

  test "an old address that answers not found is named, with what to do" do
    ready do
      answers["/rekishi"] = [404, {}, ""]
      assert_includes problems, "https://#{HOST}/rekishi answers \"not found\". Publish the page /rekishi, or let the old address lead to another one in config/legacy_addresses.tsv."
    end
  end

  test "an old address whose new page answers not found is named with that page" do
    ready do
      answers["/patufets/arxiu"] = [404, {}, ""]
      assert_includes problems, "https://#{HOST}/arxiupatufets, which leads to /patufets/arxiu, answers \"not found\". Publish the page /patufets/arxiu, or let the old address lead to another one in config/legacy_addresses.tsv."
    end
  end

  test "an old address has to arrive in one step, for good, and on this site" do
    {
      [301, {"location" => "https://other.example.com/"}, ""] => "sends people to another site, other.example.com",
      [301, {"location" => "https://#{HOST}/arxiupatufets"}, ""] => "needs more than one step",
      [302, {"location" => "https://#{HOST}/blog"}, ""] => "leads to its new page only for now (302)",
      [500, {}, ""] => "fails (500)"
    }.each do |answer, words|
      ready do
        answers["/so/something"] = answer
        assert_includes Launch::OldAddresses.new(HOST).problems.sole, "https://#{HOST}/so/something #{words}"
      end
    end
  end

  test "an old address that leads to one without https is named, and one with a question is followed with it" do
    ready do
      answers["/so/something"] = [301, {"location" => "http://#{HOST}/blog"}, ""]
      assert_includes Launch::OldAddresses.new(HOST).problems.sole, "leads to an address without https"

      answers["/so/something"] = [301, {"location" => "https://#{HOST}/blog?q=caf%C3%A9"}, ""]
      answers["/blog?q=caf%C3%A9"] = [404, {}, ""]
      assert_includes Launch::OldAddresses.new(HOST).problems.sole, "leads to /blog, answers \"not found\""
    end
  end

  test "an old address that arrives at another page than the one written down is named, in both languages and from a list" do
    wrong = [301, {"location" => "https://#{HOST}/"}, ""]
    ready do
      answers["/so/something"] = answers["/from-a-list"] = wrong
      answers["/ja/from-a-list"] = [301, {"location" => "https://#{HOST}/ja"}, ""]
      assert_equal [
        "https://#{HOST}/ja/from-a-list leads to /ja, and it should lead to /blog. Correct where it leads in config/legacy_addresses.tsv.",
        "https://#{HOST}/so/something leads to /, and it should lead to /blog. Correct where it leads in config/legacy_addresses.tsv.",
        "https://#{HOST}/from-a-list leads to /, and it should lead to /blog. Correct where it leads in config/legacy_addresses.tsv."
      ].sort, Launch::OldAddresses.new(HOST, others: ["/from-a-list\t/blog"]).problems.sort
    end
  end

  test "an old address that answers by itself, and should lead to another page, is named" do
    ready do
      answers["/so/something"] = answers["/from-a-list"] = page("Welcome")
      assert_equal %w[/from-a-list /so/something].map { "https://#{HOST}#{it} leads to #{it}, and it should lead to /blog. Correct where it leads in config/legacy_addresses.tsv." },
        Launch::OldAddresses.new(HOST, others: ["/from-a-list\t/blog", "/ja/from-a-list\t/"]).problems.grep_v(%r{/ja/}).sort
    end
  end

  test "an address where we have published another page since is right" do
    ready do
      assert_empty Launch::OldAddresses.new(HOST, others: ["/qui-som\t/blog"]).problems
    end
  end

  test "an old address can lead to where its page has moved" do
    ready do
      pages(:about).move_to("/moved-since")
      answers["/from-a-list"] = [301, {"location" => "https://#{HOST}/moved-since"}, ""]
      answers["/ja/from-a-list"] = [301, {"location" => "https://#{HOST}/ja/moved-since"}, ""]
      assert_empty Launch::OldAddresses.new(HOST, others: ["/from-a-list\t/qui-som"]).problems
    end
  end

  test "an address that a page of ours had goes to that page, whatever the list says" do
    ready do
      pages(:about).move_to("/moved-since")
      answers["/qui-som"] = [301, {"location" => "https://#{HOST}/moved-since"}, ""]
      answers["/ja/qui-som"] = [301, {"location" => "https://#{HOST}/ja/moved-since"}, ""]
      assert_empty Launch::OldAddresses.new(HOST, others: ["/qui-som\t/blog"]).problems
    end
  end

  test "a list can have addresses as a browser copies them, and where each leads" do
    ready do
      list = Launch::OldAddresses.new(HOST, others: ["/cal%C3%A7ots", "/castanyes\t/blog"]).list
      assert_equal %w[/calçots /ja/calçots /castanyes /ja/castanyes], list & %w[/calçots /ja/calçots /cal%C3%A7ots /castanyes /ja/castanyes]
    end
  end

  test "both languages of an old address are asked for, and what the import and a member added" do
    Address.create! path: "/old-post-of-the-import", kind: "wix", place: "/blog"
    on_the_live_site old: {"/rekishi" => "/rekishi", "/ja/only-japanese" => "/blog", "/so/*" => "/blog"} do
      list = Launch::OldAddresses.new(HOST, others: ["# a note", "", "/from-a-list "]).list

      assert_equal %w[/from-a-list /ja/from-a-list /ja/only-japanese /ja/old-post-of-the-import /ja/rekishi /ja/so/something /old-post-of-the-import /rekishi /so/something].sort,
        (list - Address.short.flat_map { [it.path, "/ja#{it.path}"] }).sort
    end
  end

  test "a page with a link to one of ours that visitors cannot open is named, in the language of the page" do
    ready do
      pages(:home).save_draft("ja", seen: editions(:home_ja).mark, by: nil, title: "ホーム", blocks: [{kind: "text", body: %(<p><a href="/blog/taller-de-cuina#res">A</a> <a href="/no-hi-es?x=1">B</a> <a href="https://example.com/no-hi-es">C</a> <a href="https://#{HOST}/tampoc">D</a> <a href="//#{HOST}/ni-aixo">E</a> <a href="https://#{HOST}//doble">F</a></p>)}]).publish(by: nil)
      Address.find_by!(path: "/contacte").owner.update! hidden_at: Time.current

      assert_equal [
        "The link to //doble in https://#{HOST}/ja leads to a page that visitors cannot open (404). Publish that page, or take the link out.",
        "The link to /contacte in https://#{HOST}/qui-som leads to a page that visitors cannot open (404). Publish that page, or take the link out.",
        "The link to /ja/contacte in https://#{HOST}/ja/qui-som leads to a page that visitors cannot open (404). Publish that page, or take the link out.",
        "The link to /ja/no-hi-es?x=1 in https://#{HOST}/ja leads to a page that visitors cannot open (404). Publish that page, or take the link out.",
        "The link to /ni-aixo in https://#{HOST}/ja leads to a page that visitors cannot open (404). Publish that page, or take the link out.",
        "The link to /tampoc in https://#{HOST}/ja leads to a page that visitors cannot open (404). Publish that page, or take the link out."
      ], problems.sort
    end
  end

  test "a link is followed as a browser does it" do
    ready do
      pages(:home).save_draft("ca", seen: editions(:home_ca).mark, by: nil, title: "Inici", blocks: [{kind: "text", body: %(<p><a href="/arxiu%3Fantic">A</a> <a href="/càntir 100%">B</a> <a href="/blog/antic">C</a></p>)}]).publish(by: nil)
      answers["/arxiu%3Fantic"] = answers["/c%C3%A0ntir%20100%25"] = page("Hola")
      answers["/blog/antic"] = [302, {"location" => "calcotada"}, ""]

      assert_empty problems
      answers["/c%C3%A0ntir%20100%25"] = [500, {}, ""]
      assert_equal ["The link to /càntir%20100% in https://#{HOST}/ fails (500). Look at the incidents of the workspace, and try again."], problems
    end
  end

  test "a home page of more than 2 MB on a phone is named with its weight and what weighs most" do
    ready do
      answers["/"] = page %(<img src="/large.webp">)
      answers["/large.webp"] = [200, {"content-type" => "image/webp"}, "x" * 2_100_000]

      assert_equal "The home page https://#{HOST}/ weighs 2.1 MB on a phone, and at most it can weigh 2.0 MB. Take away pictures or choose smaller ones. The heaviest are /large.webp (2.1 MB) and / (0.0 MB).", problems.sole
    end
  end

  test "a part of the home page that fails is named, and one that moved is followed" do
    ready do
      answers["/"] = page(%(<img src="/broken.webp"><img src="/moved.webp">))
      answers["/broken.webp"] = [500, {}, ""]
      answers["/moved.webp"] = [302, {"location" => "/large.webp"}, ""]
      answers["/large.webp"] = [200, {"content-type" => "image/webp"}, "x" * 2_100_000]

      heavy, broken = weight
      assert_match "/large.webp (2.1 MB)", heavy
      assert_equal "A part of the home page https://#{HOST}/ does not load, so its weight is not known: /broken.webp (500). Look at the incidents of the workspace, and try again.", broken
    end
  end

  test "the home page in Japanese is weighed too" do
    ready do
      answers["/ja"] = page %(<img src="/large.webp">)
      answers["/large.webp"] = [200, {"content-type" => "image/webp"}, "x" * 2_100_000]
      assert_match "https://#{HOST}/ja weighs 2.1 MB", weight.sole
    end
  end

  test "of each picture counts the size that a phone chooses, once, also inside a frame" do
    ready do
      answers["/large.webp"] = answers["/framed.webp"] = [200, {"content-type" => "image/webp"}, "x" * 1_500_000]
      small = [200, {"content-type" => "image/webp"}, "x" * 10_000]
      answers["/small.webp"] = answers["/half.webp"] = small
      picture = %(<img src="/large.webp" srcset="/half.webp 640w, /small.webp 1280w, /large.webp 2560w" sizes="(min-width: 64rem) 50vw, 100vw">)

      answers["/"] = page(picture * 3)
      assert_empty weight
      assert_requested :get, "https://#{HOST}/small.webp", times: 1
      assert_not_requested :get, "https://#{HOST}/half.webp"

      answers["/"] = page(picture.sub("100vw\"", "50vw\""))
      assert_empty weight
      assert_requested :get, "https://#{HOST}/half.webp", times: 1

      answers["/"] = page(%(<img src="/large.webp"><turbo-frame src="/frame" loading="lazy"></turbo-frame>))
      answers["/frame"] = page(%(<img src="/framed.webp">))
      assert_match "weighs 3.0 MB", weight.sole
    end
  end

  test "a phone reads what a page says for its screen, and leaves what it says for others" do
    ready do
      answers["/large.webp"] = [200, {"content-type" => "image/webp"}, "x" * 2_100_000]
      answers["/small.webp"] = [200, {"content-type" => "image/webp"}, "x" * 10_000]
      picture = ->(sizes) { page %(<img src="/large.webp" srcset="/small.webp 800w, /large.webp 1480w" sizes="#{sizes}">) }

      ["(min-resolution: 2.5dppx) and (min-width: 64rem) 100vw, (min-resolution: 2.5dppx) 60vw, 100vw", "(min-resolution: 2.5dppx) and (max-width: 40rem) 60vw, 100vw"].each do |sizes|
        answers["/"] = picture[sizes]
        assert_empty weight, sizes
      end

      ["(min-resolution: 4dppx) 60vw, 100vw", "(max-resolution: 2dppx) 60vw, 100vw", "(min-resolution: 2.5dppx) and (orientation: landscape) 60vw, 100vw"].each do |sizes|
        answers["/"] = picture[sizes]
        assert_match "weighs 2.1 MB", weight.sole, sizes
      end
    end
  end

  test "a phone gets the picture of a card in the size made for phones" do
    ready do
      photo = ready_photo draw(2400, 1600)
      answers["/"] = page(ApplicationController.render(partial: "public/posts/card_picture", locals: {photo:}))
      photo.page_versions.each { answers[it.address] = [200, {"content-type" => "image/webp"}, "x"] }

      assert_empty weight
      assert_requested :get, "https://#{HOST}#{photo.address(:medium)}", times: 1
      %i[thumbnail large full].each { assert_not_requested :get, "https://#{HOST}#{photo.address(it)}" }
    end
  end

  test "what comes from another site does not count, and what a style sheet asks for does" do
    ready do
      answers["/"] = page(%(<link rel="stylesheet" href="/a.css"><img src="https://other.example.com/large.webp"><script src="data:,x"></script>))
      answers["/large.webp"] = [200, {"content-type" => "image/webp"}, "x" * 2_100_000]
      answers["/a.css"] = [200, {"content-type" => "text/css"}, "a { background: url('/pattern.png') }"]
      answers["/pattern.png"] = [200, {"content-type" => "image/png"}, "x" * 2_100_000]

      assert_equal ["/pattern.png (2.1 MB)"], weight.sole.scan(/\S+ \(2.1 MB\)/)
    end
  end

  test "the weight is that of what travels, which is compressed" do
    ready do
      answers["/"] = page("Hola " * 500_000).then { |status, headers, body| [status, {**headers, "content-encoding" => "gzip"}, ActiveSupport::Gzip.compress(body)] }

      assert_empty weight
      assert_requested :get, "https://#{HOST}/", headers: {"Accept-Encoding" => "gzip"}
    end
  end

  test "a page that Cloudflare does not store is named, and what to do" do
    ready do
      answers["/blog"] = [200, {"cache-control" => "no-store"}, ""]
      stub_const(EdgeCheck, :TRIES, 1) { assert_match %r{\ACloudflare does not treat this page as it has to: #{HOST}/blog: .* Repeat the last deploy}o, problems.sole }
    end
  end

  test "each record of the mail that is missing is named" do
    {
      ["casal.example", Domain::Records::MX] => "does not go to Google",
      ["casal.example", Domain::Records::TXT] => "SPF",
      ["google._domainkey.casal.example", Domain::Records::TXT] => "google._domainkey",
      ["_dmarc.casal.example", Domain::Records::TXT] => "_dmarc"
    }.each do |record, words|
      @_domain = nil
      assert_empty mail_records.problems
      domain.records.delete record
      assert_includes mail_records.problems.sole, words
    end
  end

  test "records that cannot be read are not taken for missing ones" do
    domain.records.delete ["casal.example", Domain::Records::NS]
    assert_raises(Launch::Unreachable) { mail_records.problems }

    @_domain = nil
    domain.define_singleton_method(:getresources) { |*| raise Resolv::ResolvError }
    assert_raises(Launch::Unreachable) { mail_records.problems }
    assert_raises(Launch::Unreachable) { mail_records.postmark? }
  end

  test "mail that goes to another company than Google is wrong, also only a part of it" do
    google = domain.records[["casal.example", Domain::Records::MX]]
    other = Domain::Records::MX.new(1, Resolv::DNS::Name.create("mx.google.com.other.example."))
    [[other], [*google, other]].each do |servers|
      domain.records[["casal.example", Domain::Records::MX]] = servers
      assert_includes mail_records.problems.sole, "does not go to Google"
    end
  end

  test "a list of senders without Google is wrong" do
    domain.records[["casal.example", Domain::Records::TXT]] = [Domain::Records::TXT.new("v=spf1 -all")]

    assert_includes mail_records.problems.sole, "SPF"
  end

  test "what is wrong with the mail is one of the problems of the site" do
    ready do
      domain.records.delete ["_dmarc.casal.example", Domain::Records::TXT]
      assert_includes problems.sole, "_dmarc"
    end
  end

  test "a part that is on without its keys is named with them" do
    Part[:public_site].switch_off
    on_the_server do
      assert_includes problems, "The part \"#{Part[:newsletter].label}\" is on without its keys (#{Part[:newsletter].missing_keys.join ", "}). Put them in with bin/service_key, or switch it off."
      Part[:newsletter].switch_off
      assert_empty problems.grep(/#{Part[:newsletter].label}/)
    end
  end

  test "one record that was invented is enough to be not ready" do
    ready do
      posts(:calcotada).update! test_data: true
      assert_equal "There is invented data left: posts 1. Delete it with bin/rails \"test_data:delete\".", problems.sole
    end
  end

  test "an invented member without the mark is named too" do
    ready do
      Member.create! name: "Dolors Prova", email_address: "dolors@example.com"
      assert_equal "Dolors Prova is an invented member who can enter the workspace. Remove them under \"Membres\".", problems.sole

      Member.last.update! test_data: true
      assert_match(/\AThere is invented data left/, problems.sole)
    end
  end

  test "while the public site is off nothing of it is asked for, and that is said" do
    ready do
      Part[:public_site].switch_off
      WebMock.reset_executed_requests!

      assert_match "The part \"#{Part[:public_site].label}\" is off", problems.sole
      assert_not_requested :any, /#{HOST}/o
    end
  end

  test "a site that does not answer is not a list of problems" do
    ready do
      stub_request(:any, /#{HOST}/o).to_timeout
      assert_raises(Launch::Unreachable) { problems }
    end
  end

  private

  # Nothing invented, as far as the platform can tell, and members of a real domain.
  def ready(&)
    TestData.tables.each { ApplicationRecord.connection.execute "UPDATE #{it} SET test_data = 0" }
    Identity.where(id: Member.current.select(:identity_id)).find_each { it.update_columns email_address: it.email_address.sub("example.com", "casal.example") }
    on_the_live_site(&)
  end

  def problems = Launch::Check.new(HOST, mail_records:).problems
  def weight = Launch::HomeWeight.new(HOST).problems
  def page(html) = [200, {"content-type" => "text/html; charset=utf-8", "cache-control" => "max-age=0, public, s-maxage=86400"}, "<!DOCTYPE html><html><body>#{html}</body></html>"]
end
