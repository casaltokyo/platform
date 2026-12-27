require "test_helper"
require "support/forgery_protection"
require "support/passkey_device"
require "support/rate_limits"

class AccessTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ForgeryProtection
  include RateLimits

  # Stands for the page of a participant.
  class FamilyController < Open::BaseController
    signed_in_only
    def show = render(plain: "Família de #{Current.identity.email_address}")
  end

  # Stands for the task of an outside contributor.
  class SheetController < Open::BaseController
    opened_by_personal_link "teacher_sheet"
    def show = render(plain: "Full per a #{@personal_link.person}")
  end

  test "a member signs in with the code and arrives in the workspace" do
    ask_for_code "anna@example.com"
    type mail_code

    assert_redirected_to gestio_root_path
    follow_redirect!
    assert_response :success
  end

  test "a member who opened a page of the workspace gets to it after signing in" do
    get gestio_incidents_path(page: 2)
    assert_redirected_to sign_in_path
    assert_equal "no-store", response.headers["cache-control"]

    ask_for_code "anna@example.com"
    type mail_code
    assert_redirected_to gestio_incidents_path(page: 2)
  end

  test "somebody who is not signed in changes nothing in the workspace, whatever the form says" do
    protect_from_forgery { patch gestio_part_path("newsletter"), params: {on: "0"} }

    assert_redirected_to sign_in_path
    assert Part.on?(:newsletter)
  end

  test "somebody who is not of the board gets to their own page" do
    ask_for_code "carla@example.com"
    type mail_code

    assert_redirected_to account_path
    follow_redirect!
    assert_select "main", /carla@example.com/
    assert_select "a[href='#{gestio_root_path}']", 0
  end

  test "somebody who is not of the board and opened an address of the workspace gets to their own page" do
    get gestio_parts_path
    assert_redirected_to sign_in_path
    enter "carla@example.com"

    assert_redirected_to account_path
  end

  test "a session of somebody who is not of the board gets not found on every address of the workspace" do
    sign_in identities(:carla)
    assert_equal 200, get(account_path)

    addresses = Rails.application.routes.routes.select { it.defaults[:controller].to_s.start_with? "gestio/" }
    assert_operator addresses.size, :>=, 8
    addresses.each do |route|
      path = route.format(route.required_parts.index_with("1"))
      protect_from_forgery { assert_equal 404, process(route.verb.downcase.to_sym, path), "#{route.verb} #{path}" }
    end
  end

  test "an unknown address gets the same page and no mail" do
    known, unknown = %w[anna@example.com nobody@example.com].map do |address|
      ask_for_code address
      assert_redirected_to access_code_path
      follow_redirect!
      page = response.body.gsub(address, "ADDRESS").gsub(/name="authenticity_token" value="[^"]*"/, "")
      type "000000"
      follow_redirect!
      [page, css_select("[role=alert]").text]
    end

    assert_includes known.first, "ADDRESS"
    assert_equal known, unknown
    assert_equal ["anna@example.com"], Fake::PostmarkGateway.sent.sole[:mail].to
  end

  test "a wrong code says so, and the right one still works" do
    ask_for_code "anna@example.com"
    type "12"
    assert_redirected_to access_code_path
    follow_redirect!
    assert_select "[role=alert]", /Aquest codi no serveix.*entra amb l'enllaç del correu/

    type mail_code
    assert_redirected_to gestio_root_path
  end

  test "a code works only in the window that asked for it" do
    ask_for_code "anna@example.com"
    code = mail_code
    open_session do |other|
      other.patch access_code_path, params: {code:}
      other.assert_redirected_to sign_in_path
    end
  end

  test "opening the link does nothing until the button is pressed, and it works once" do
    ask_for_code "anna@example.com"
    secret = mail_link_secret

    2.times do
      get access_link_path(secret:)
      assert_select "form input[name=secret]"
      assert_select "main", /anna@example.com/
    end
    assert_empty Session.all

    post access_link_path, params: {secret:}
    assert_redirected_to gestio_root_path

    get access_link_path(secret:)
    assert_select "h1", "Aquest enllaç ja no serveix"
    post access_link_path, params: {secret:}
    assert_redirected_to access_link_path
    assert_equal 1, Session.count
  end

  test "in Japanese the pages, the mail and its link are in Japanese" do
    get sign_in_path(locale: :ja)
    assert_select "html[lang=ja] h1", "ログイン"
    assert_select "form[action='/ja/entra']"

    perform_enqueued_jobs { post sign_in_path(locale: :ja), params: {email: "carla@example.com"} }
    assert_redirected_to "/ja/entra/codi"
    assert_match(/\Aログインコード：\d{6}/, last_mail.subject)
    assert_includes last_mail.text_part.decoded, "/ja/entra/enllac?secret="

    patch "/ja/entra/codi", params: {code: mail_code}
    assert_redirected_to "/ja/compte"
  end

  test "every page of somebody who is signed in exists in Japanese" do
    sign_in identities(:carla)

    [account_path(locale: :ja), new_passkey_path(locale: :ja)].each do |path|
      get path
      assert_response :success
      assert_select "html[lang=ja] h1"
      assert_select "[class*=translation_missing]", count: 0
    end
  end

  test "the browser keeps no copy of a page with a challenge, which would be a used one" do
    get sign_in_path
    assert_select "meta[name=turbo-cache-control][content=no-cache]"

    sign_in identities(:carla)
    get new_passkey_path
    assert_select "meta[name=turbo-cache-control][content=no-cache]"
  end

  test "the language comes from the address only" do
    get sign_in_path, headers: {"Accept-Language" => "ja"}

    assert_select "html[lang=ca] h1", "Entra"
  end

  test "a page of a participant sends whoever is not signed in to the form, and back" do
    with_family_page do
      get "/ja/familia"
      assert_redirected_to "/ja/entra"

      perform_enqueued_jobs { post "/ja/entra", params: {email: "carla@example.com"} }
      patch "/ja/entra/codi", params: {code: mail_code}
      assert_redirected_to "/ja/familia"
      follow_redirect!
      assert_equal "Família de carla@example.com", response.body
    end
  end

  test "whoever changes the language while signing in comes back in the new one" do
    with_family_page do
      {"/familia" => "/ja/familia", "/compte/claus/nova" => "/ja/compte/claus/nova", "/gestio/parts" => "/gestio/parts"}.each do |asked, reached|
        reset!
        get asked
        assert_redirected_to "/entra"
        perform_enqueued_jobs { post "/ja/entra", params: {email: "anna@example.com"} }
        patch "/ja/entra/codi", params: {code: mail_code}
        assert_redirected_to reached
      end

      reset!
      get "/ja/compte/claus/nova"
      perform_enqueued_jobs { post "/entra", params: {email: "anna@example.com"} }
      patch "/entra/codi", params: {code: mail_code, passkeys: "1"}
      assert_redirected_to "/compte/claus/nova"
    end
  end

  test "a personal link opens its page, and a cancelled one or another task's does not" do
    link = PersonalLink.create!(task: "teacher_sheet", subject: parts(:activities), person: "Dolors", expires_at: 1.day.from_now, added_by: members(:anna))
    other = PersonalLink.create!(task: "photo_uploads", subject: parts(:activities), person: "Dolors", expires_at: 1.day.from_now, added_by: members(:anna))

    with_family_page do
      get "/full", params: {secret: link.secret}
      assert_equal "Full per a Dolors", response.body

      assert_equal 404, get("/full", params: {secret: other.secret})
      assert_equal 404, get("/full")
      link.cancel by: members(:anna)
      assert_equal 404, get("/full", params: {secret: link.secret})
    end
  end

  test "signing out closes the session, also for a copy of its cookie" do
    sign_in members(:anna)
    copy = cookies[Authentication::COOKIE]
    delete session_path
    assert_redirected_to sign_in_path

    cookies[Authentication::COOKIE] = copy
    get gestio_root_path
    assert_redirected_to sign_in_path
  end

  test "the identifier of a session, without the signature of the server, opens nothing" do
    session = identities(:anna).sessions.create!(opened_by: :email)
    cookies[Authentication::COOKIE] = session.id
    get gestio_root_path

    assert_redirected_to sign_in_path
  end

  test "the page of the link keeps its secret out of the log, and the form its code" do
    ask_for_code "anna@example.com"
    code, secret = mail_code, mail_link_secret
    log = log_of do
      get access_link_path(secret:)
      type code
    end

    assert_includes log, "[FILTERED]"
    assert_not_includes log, code
    assert_not_includes log, secret
    assert_not_includes log, CGI.escape(secret)
  end

  test "a passkey is offered once, to a browser that has them" do
    enter "carla@example.com"
    assert_redirected_to account_path

    enter "carla@example.com", passkeys: "1"
    assert_redirected_to new_passkey_path(return_to: account_path)
    follow_redirect!
    assert_select "a[href='#{account_path}']", "Ara no"
    get css_select("header a[hreflang=ja]").first["href"]
    assert_select "main a[href='/ja/compte']"

    enter "carla@example.com", passkeys: "1"
    assert_redirected_to account_path
  end

  test "the offer of a passkey leads only to a page of ours" do
    sign_in identities(:carla)

    ["javascript://www.example.com/%0aalert(1)", "//evil.example", "https://evil.example/"].each do |address|
      get new_passkey_path(return_to: address)
      assert_select "a", text: "Ara no" do |links|
        assert_equal [account_path], links.pluck(:href)
      end
    end

    get new_passkey_path(return_to: "/ja?page=2#end")
    assert_equal "/?page=2#end", css_select("main a").last["href"]

    get new_passkey_path(return_to: "/ja//evil.example")
    assert_select "main a[href='#{account_path}']", "Ara no"
  end

  test "signing in is possible while every part is off" do
    Part.find_each(&:switch_off)
    get sign_in_path
    assert_response :success
  end

  test "signing in from a page in Japanese gives a new Rails session, and the workspace's address without a language" do
    post "/ja/entra", params: {email: "anna@example.com"}
    perform_enqueued_jobs
    before = session.id.public_id
    patch "/ja/entra/codi", params: {code: mail_code}

    assert_redirected_to "/gestio"
    assert_not_equal before, session.id.public_id
  end

  test "somebody who has a passkey is not offered one" do
    sign_in identities(:carla)
    add_passkey PasskeyDevice.new, identities(:carla)

    enter "carla@example.com", passkeys: "1"
    assert_redirected_to account_path
  end

  test "signing in again closes the session of before, also for whoever copied its cookie" do
    sign_in members(:anna)
    copy = cookies[Authentication::COOKIE]
    enter "anna@example.com"
    cookie = Array(response.headers["set-cookie"]).flat_map(&:lines).find { it.start_with? "casal_access=" }
    assert_match(/expires=.*httponly.*samesite=lax/i, cookie)
    assert_equal 200, get(gestio_root_path)

    cookies[Authentication::COOKIE] = copy
    get gestio_root_path
    assert_redirected_to sign_in_path
  end

  test "a new challenge for the page that adds a passkey works, while the session is a new one" do
    sign_in identities(:anna)
    get new_passkey_path(format: :json)
    challenge = response.parsed_body
    assert_equal identities(:anna).id, WebAuthn.standard_encoder.decode(challenge.dig("options", "user", "id"))
    assert PasskeyChallenge.spend(challenge["challenge_token"], purpose: "add to #{identities(:anna).id}")

    travel 15.minutes + 1.second
    get new_passkey_path(format: :json)
    assert_response :forbidden
  end

  test "the language comes only from the path" do
    %w[ja fr].each do |locale|
      get sign_in_path, params: {locale:}
      assert_select "h1", "Entra"
    end
  end

  test "an address that is too long for the cookie gets the same page as any other" do
    ask_for_code "a" * 5000 + "@example.com"
    assert_redirected_to access_code_path
  end

  test "a page whose address is too long for the cookie sends to the form too" do
    get gestio_parts_path(a: "a" * 5000)
    assert_redirected_to sign_in_path
    enter "anna@example.com"
    assert_redirected_to gestio_root_path
  end

  test "a passkey is added only from a session opened by email in the last 15 minutes" do
    device = PasskeyDevice.new
    sign_in identities(:anna), created_at: 21.minutes.ago
    add_passkey device
    assert_redirected_to new_passkey_path
    assert_empty Passkey.all
    follow_redirect!
    assert_select "form[action='#{sign_in_path}'] input[name=email][value='anna@example.com']"
    assert_select "[data-controller=passkey]", 0

    sign_in identities(:anna), opened_by: "passkey"
    add_passkey device
    assert_empty Passkey.all

    sign_in identities(:anna)
    perform_enqueued_jobs { add_passkey device }
    assert_redirected_to account_path
    assert_equal identities(:anna), Passkey.sole.identity
    assert_match(/clau d'accés nova/, last_mail.subject)
  end

  test "a passkey made without the finger or the code of the phone is not added, and the page says so" do
    sign_in identities(:anna)
    request = Passkey.request_for(identities(:anna))
    post passkeys_path, params: {answer: PasskeyDevice.new.make(request, user_verified: false).to_json, challenge_token: request.challenge_token}

    assert_redirected_to new_passkey_path(return_to: account_path)
    assert_predicate flash[:alert], :present?
    assert_empty Passkey.all

    post passkeys_path, params: {answer: PasskeyDevice.new.make(request, user_verified: false).to_json, challenge_token: request.challenge_token, return_to: "/gestio/parts"}
    assert_redirected_to new_passkey_path(return_to: "/gestio/parts")
  end

  test "after five wrong codes the right one opens nothing" do
    ask_for_code "anna@example.com"
    5.times { type "0" }
    type mail_code

    assert_redirected_to access_code_path
    assert_empty Session.all
  end

  test "a former member who asks for a code before mail reaches everybody gets none, and leaves no incident" do
    member = Member.create!(name: "Dolors Prova", email_address: "dolors@example.org")
    ask_for_code "dolors@example.org"
    assert_equal ["dolors@example.org"], last_mail.to
    Fake::PostmarkGateway.sent.clear
    member.remove by: members(:anna)
    ask_for_code "dolors@example.org"

    assert_redirected_to access_code_path
    assert_empty Fake::PostmarkGateway.sent
    assert_empty Incident.all
  end

  test "a passkey that the phone made just before the 15 minutes were over is still added" do
    sign_in identities(:anna), created_at: 14.minutes.ago
    request = Passkey.request_for(identities(:anna))
    answer = PasskeyDevice.new.make(request)
    travel 4.minutes

    post passkeys_path, params: {answer: answer.to_json, challenge_token: request.challenge_token}
    assert_redirected_to account_path
    assert_equal identities(:anna), Passkey.sole.identity
  end

  test "whoever asks for a code to add a passkey comes back to add it, and whoever only looked does not" do
    sign_in identities(:anna), created_at: 16.minutes.ago
    get new_passkey_path
    assert_select "form[action='#{sign_in_path}'] input[name=to_add_passkey][value='1']"
    enter "anna@example.com"
    assert_redirected_to gestio_root_path

    sign_in identities(:carla), created_at: 16.minutes.ago
    perform_enqueued_jobs { post sign_in_path, params: {email: "carla@example.com", to_add_passkey: "1"} }
    type mail_code, passkeys: "1"
    assert_redirected_to new_passkey_path
  end

  test "a passkey signs in, and a refused one does not" do
    device = PasskeyDevice.new
    sign_in identities(:anna)
    add_passkey device
    delete session_path

    use_passkey device, user_verified: false
    assert_redirected_to sign_in_path
    follow_redirect!
    assert_select "[role=alert]", /no serveix/

    use_passkey device
    assert_redirected_to gestio_root_path
    follow_redirect!
    assert_response :success
    get account_path
    assert_select "main", /Últim ús: #{Date.current.day} /
  end

  test "the passkey of a removed member opens nothing, and the open window is out on its next request" do
    device = PasskeyDevice.new
    sign_in members(:bernat)
    add_passkey device, identities(:bernat)
    assert_equal 1, Passkey.count
    assert_equal 200, get(gestio_root_path)

    members(:bernat).remove by: members(:anna)
    get gestio_root_path
    assert_redirected_to sign_in_path
    use_passkey device
    assert_redirected_to sign_in_path
  end

  test "removing a passkey signs out the other windows of that person, and only those" do
    sign_in members(:anna)
    add_passkey PasskeyDevice.new
    here = Session.sole
    identities(:anna).sessions.create! opened_by: :passkey
    others = identities(:bernat).sessions.create!(opened_by: :email)

    get account_path
    assert_select "li h3", 1
    delete passkey_path(id: Passkey.sole)

    assert_redirected_to account_path
    assert_empty Passkey.all
    assert_equal [here, others].sort_by(&:id), Session.order(:id)
  end

  test "nobody removes the passkey of somebody else" do
    passkey = identities(:bernat).passkeys.create!(webauthn_id: "1", public_key: "1", sign_count: 0)
    sign_in members(:anna)

    assert_equal 404, delete(passkey_path(id: passkey))
    assert_equal [passkey], Passkey.all
  end

  test "until the browser shows that it has passkeys, both buttons for them are hidden" do
    get sign_in_path
    assert_select "form[data-controller=passkey][hidden]"

    sign_in identities(:anna)
    get new_passkey_path
    assert_select "form[data-controller=passkey][hidden]"
  end

  test "a page that stays open gets a new challenge" do
    get new_passkey_session_path

    assert_equal "casal.localhost", response.parsed_body.dig("options", "rpId")
    assert_predicate response.parsed_body["challenge_token"], :present?
  end

  test "one address of the network asks for 30 codes in 15 minutes, and another is not affected" do
    with_rate_limits do
      30.times { ask_from "198.51.100.7", "a#{it}@example.com" }
      assert_redirected_to access_code_path
      ask_from "198.51.100.7", "anna@example.com"
      assert_refused

      ask_from "198.51.100.8", "anna@example.com"
      assert_redirected_to access_code_path
    end
  end

  test "one person gets 10 codes in an hour, from wherever and however they are asked for" do
    with_rate_limits do
      10.times { ask_from "198.51.100.#{it}", "anna@example.com" }
      assert_redirected_to access_code_path
      ask_from "198.51.100.20", " Anna@example.com "
      assert_refused
      assert_equal 10, AccessCode.count
    end
  end

  test "one place gets 5 codes in an hour for one person, who still gets one somewhere else" do
    with_rate_limits do
      5.times { ask_from "198.51.100.7", "anna@example.com" }
      assert_redirected_to access_code_path
      30.times { ask_from "198.51.100.7", " Anna@example.com " }
      assert_refused
      ask_from "198.51.100.7", "carla@example.com"
      assert_redirected_to access_code_path

      ask_from "198.51.100.8", "anna@example.com"
      assert_redirected_to access_code_path
      assert_equal 7, AccessCode.count
    end
  end

  test "the addresses of IPv6 of one home count as one place" do
    with_rate_limits do
      5.times { ask_from "2001:db8:1:1::#{it}", "anna@example.com" }
      assert_redirected_to access_code_path
      ask_from "2001:db8:1:1:ffff::1", "anna@example.com"
      assert_refused
      ask_from "2001:db8:1:2::1", "anna@example.com"
      assert_redirected_to access_code_path

      26.times { ask_from "2001:db8:1:1::#{it}", "a#{it}@example.com" }
      assert_refused

      5.times { ask_from "::ffff:198.51.100.7", "carla@example.com" }
      ask_from "::ffff:198.51.100.8", "carla@example.com"
      assert_redirected_to access_code_path
    end
  end

  test "typing codes, pressing links and using passkeys are limited to 30 in 15 minutes" do
    ask_for_code "anna@example.com"
    code = mail_code

    with_rate_limits do
      [-> { type "0" }, -> { post access_link_path, params: {secret: "x"} }, -> { post passkey_session_path, params: {answer: "{}", challenge_token: "x"} }].each do |try|
        get sign_in_path
        30.times { try.call }
        assert_not_equal I18n.t("open.too_many_tries"), flash[:alert]
        try.call
        assert_refused
      end
      type code
      assert_refused
    end
    assert_empty Session.all
  end

  private

  def ask_for_code(email) = perform_enqueued_jobs { post sign_in_path, params: {email:} }
  def ask_from(ip, email) = post(sign_in_path, params: {email:}, headers: {"X-Forwarded-For" => ip})
  def type(code, **) = patch(access_code_path, params: {code:, **})

  def enter(email, **)
    ask_for_code email
    type mail_code, **
  end

  def last_mail = Fake::PostmarkGateway.sent.last[:mail]
  def mail_code = last_mail.subject[/\d{6}/]
  def mail_link_secret = CGI.unescape(last_mail.text_part.decoded[/secret=(\S+)/, 1])

  def add_passkey(device, identity = identities(:anna))
    request = Passkey.request_for(identity)
    post passkeys_path, params: {answer: device.make(request).to_json, challenge_token: request.challenge_token}
  end

  def use_passkey(device, **)
    request = Passkey.request
    post passkey_session_path, params: {answer: device.answer(request, **).to_json, challenge_token: request.challenge_token}
  end

  def assert_refused
    assert_redirected_to sign_in_path
    assert_equal I18n.t("open.too_many_tries"), flash[:alert]
  end

  def with_family_page
    with_routing do |routes|
      routes.draw do
        scope "(:locale)", locale: /ja/ do
          get "familia", to: "access_test/family#show"
          get "full", to: "access_test/sheet#show"
        end
        %w[access gestio].each { instance_eval Rails.root.join("config/routes/#{it}.rb").read }
      end
      yield
    end
  end

  def log_of
    log = StringIO.new
    logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(log))
    rails, controllers, records = Rails.logger, ActionController::Base.logger, ActiveRecord::Base.logger
    Rails.logger = ActionController::Base.logger = logger
    ActiveRecord::Base.logger = nil
    yield
    log.string
  ensure
    Rails.logger, ActionController::Base.logger, ActiveRecord::Base.logger = rails, controllers, records
  end
end
