require "test_helper"

class PartTest < ActiveSupport::TestCase
  test "a part starts off, goes on and goes off" do
    Part.delete_all
    assert_not Part.on?(:newsletter)

    assert Part[:newsletter].switch_on
    assert Part.on?(:newsletter)

    Part[:newsletter].switch_off
    assert_not Part.on?(:newsletter)
  end

  test "the list holds every part, also the ones never switched on" do
    Part.delete_all

    assert_equal Part::KEYS.keys.map(&:to_s), Part.list.map(&:name)
    assert Part.list.none?(&:on?)
  end

  test "a name that is not on the list is an error" do
    assert_raises(KeyError) { Part.on? :newsleter }
  end

  test "a part without its key stays off and names the key" do
    Part[:card_payments].switch_off

    on_the_server stripe_publishable_key: "x", stripe_webhook_secret: "x" do
      part = Part[:card_payments]

      assert_not part.switch_on
      assert_equal ["claus que falten: stripe_secret_key"], part.errors.full_messages
      assert_not part.switch_on
      assert_not Part.on?(:card_payments)
    end
  end

  test "the expenses open without the key of the assistant, which only reads their receipts" do
    Part[:expenses].switch_off
    on_the_server do
      assert Part[:expenses].switch_on
      assert_not OpenRouterGateway.ready?(part: :expenses)
    end
    on_the_server(openrouter_api_key: "key") { assert OpenRouterGateway.ready?(part: :expenses) }
  end

  test "the activities open without the key of Google, which only the calendars need" do
    %i[activities calendars].each { Part[it].switch_off }

    on_the_server do
      assert Part[:activities].switch_on
      assert_not Part[:calendars].switch_on
      assert_equal %i[google_board_calendar_id google_public_calendar_id google_service_account], Part[:calendars].missing_keys
    end
  end

  test "a part with its keys goes on" do
    Part[:expenses].switch_off

    on_the_server(openrouter_api_key: "x") { assert Part[:expenses].switch_on }
  end

  TEST_KEYS = {stripe_publishable_key: "pk_test_x", stripe_secret_key: "sk_test_x", stripe_webhook_secret: "whsec_x"}
  LIVE_KEYS = {stripe_publishable_key: "pk_live_x", stripe_secret_key: "rk_live_x", stripe_webhook_secret: "whsec_x"}

  test "people pay with test keys only where nobody can come, and with the real ones only at the public address" do
    [
      [TEST_KEYS, %w[prova.example.com], false, nil],
      [TEST_KEYS, %w[prova.example.com], true, :test_keys_when_open],
      [TEST_KEYS, %w[prova.example.com example.com], true, :test_keys_when_open],
      [LIVE_KEYS, %w[prova.example.com], false, :live_keys_on_test_address],
      [LIVE_KEYS, %w[prova.example.com], true, :live_keys_on_test_address],
      [LIVE_KEYS, %w[prova.example.com example.com], true, nil],
      [{**LIVE_KEYS, stripe_publishable_key: "pk_test_x"}, %w[prova.example.com example.com], false, :mixed_keys]
    ].each do |keys, hosts, open, wrong|
      at_hosts(hosts) do
        on_the_server(**keys) do
          paying_and_opening.update_all switched_on_at: nil
          Part.where(name: open ? Part::OPEN_THE_SITE : "public_site").update_all switched_on_at: Time.current

          assert_equal wrong.nil?, Part[:card_payments].switch_on, [keys, hosts, open].inspect
          assert_equal [I18n.t(wrong, scope: "gestio.parts", locale: :ca)], Part[:card_payments].tap(&:switch_on).errors[:base] if wrong
        end
      end
    end
  end

  test "the server does not start with keys that must not be used where it is" do
    Part.where.not(name: "card_payments").update_all switched_on_at: nil

    at_hosts(%w[prova.example.com]) do
      on_the_server(**TEST_KEYS) { assert_nil Part.check_keys! }
      on_the_server(**LIVE_KEYS) { assert_match(/live_keys_on_test_address/, assert_raises(RuntimeError) { Part.check_keys! }.message) }
      on_the_server(**TEST_KEYS.except(:stripe_webhook_secret)) { assert_match(/card_payments \(stripe_webhook_secret\)/, assert_raises(RuntimeError) { Part.check_keys! }.message) }
    end
  end

  test "the site does not open while people pay with test keys, and nothing else is held back" do
    at_hosts(%w[prova.example.com]) do
      on_the_server(**TEST_KEYS, postmark_api_token: "x", cloudflare_api_token: "x", cloudflare_zone_id: "x") do
        Part.update_all switched_on_at: nil
        assert Part[:paypay].switch_on
        assert Part[:mail_to_everybody].switch_on
        opening = Part[:public_site]
        opening.define_singleton_method(:missing_keys) { [] }
        assert_not opening.switch_on
        assert_equal [I18n.t("gestio.parts.test_keys_when_open", locale: :ca)], opening.errors[:base]
        Part[:paypay].switch_off
        assert opening.switch_on
      end
    end
  end

  test "a part whose key has disappeared can still go off" do
    on_the_server { Part[:card_payments].switch_off }

    assert_not Part.on?(:card_payments)
  end

  test "every part has a name for the board" do
    assert_equal 12, Part.list.map(&:label).uniq.size
  end

  private

  def paying_and_opening = Part.where(name: [*Part::PAID_ONLINE, *Part::OPEN_THE_SITE])

  def at_hosts(hosts)
    Rails.configuration.x.site_hosts = hosts
    yield
  ensure
    Rails.configuration.x.site_hosts = []
  end
end
