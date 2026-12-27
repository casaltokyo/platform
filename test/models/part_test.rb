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
    Part[:card_payments].switch_off

    on_the_server stripe_publishable_key: "x", stripe_secret_key: "x", stripe_webhook_secret: "x" do
      assert Part[:card_payments].switch_on
    end
  end

  test "a part whose key has disappeared can still go off" do
    on_the_server { Part[:card_payments].switch_off }

    assert_not Part.on?(:card_payments)
  end

  test "every part has a name for the board" do
    assert_equal 12, Part.list.map(&:label).uniq.size
  end
end
