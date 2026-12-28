require "test_helper"
require "support/private_lists"
require "support/sample_lesson_packs"

class PastSalesTest < ActionDispatch::IntegrationTest
  include PrivateLists
  include SampleLessonPacks

  setup do
    import events: [old_event("sopar", "Sopar")]
    refunded = {refunds: [{refundId: "r1", amount: in_yen(1000), status: "SUCCEEDED", createdAt: "2025-11-25T01:00:00Z"}]}
    import_private contacts: [old_contact("ona", state: "UNSUBSCRIBED")], event_orders: [old_order("A1", "sopar", contact: "ona")], plan_orders: [old_plan("plan", contact: "ona")],
      payments: [old_payment("pay-A1", status: "PARTIAL_REFUND", **refunded), old_payment("p1", 9000, order: "wix-plan")], submissions: [old_message("m1", email: "ona@example.com")]
    sign_in members(:anna)
  end

  test "the page of a contact shows what was bought in the old site" do
    get gestio_contact_path(there(:contact, "ona"))

    assert_select "#purchases li", 2
    assert_select "##{dom_id there(:order, "A1")}", /Sopar.*tornat.*1.000.*5.000/m
    assert_select "##{dom_id there(:order, "plan")}", /5 classes.*9.000/m
    assert_select "#newsletter li", /llista de la web antiga/
    assert_select "#conversations li"
  end

  test "the payments and refunds show both kinds, and only a booking can give money back" do
    get gestio_payments_path
    booked, sold = there(:order, "A1").payments.sole, there(:order, "plan").payments.sole
    assert_select "##{dom_id booked} a", "Torna diners"
    assert_select "##{dom_id sold}", /5 classes.*a la web antiga/m
    assert_select "##{dom_id sold} a", count: 0

    get gestio_refunds_path
    assert_select "##{dom_id booked.refunds.sole}", /Sopar/
    get new_gestio_payment_refund_path(booked)
    assert_select "form", /Square/
    get new_gestio_payment_refund_path(sold)
    assert_response :not_found
  end

  test "a pack of here is among what its pupil bought once it is paid, and can give money back" do
    waiting, pack = offered, bought
    pack.payments.sole.dup.update! status: "cancelled", stripe_id: nil
    get gestio_contact_path(contacts(:elna))
    assert_select "##{dom_id pack}", 1
    assert_select "##{dom_id pack}", /Paquet de 10 classes.*40.000/m
    assert_select "##{dom_id waiting}", count: 0

    get new_gestio_payment_refund_path(pack.last_payment)
    assert_response :success
  end

  test "money of the old site goes back at Square, with a task" do
    payment = there(:order, "A1").payments.sole
    assert_difference(-> { Task.where(kind: "square_refund").count }) { payment.return_money "other", amount: 500, note: "Prova", by: members(:anna) }
  end

  test "a message of the old site says that it was read there" do
    get gestio_conversation_path(there(:message, "m1"))
    assert_select "p", /web antiga/
  end

  test "a deleted contact leaves what was bought without a name" do
    there(:contact, "ona").destroy!
    get gestio_payments_path
    sold = "##{dom_id there(:order, "plan").payments.sole}"
    assert_select sold, /5 classes/
    assert_select "#{sold} h3", I18n.t("gestio.payments.index.forgotten", locale: :ca)
  end
end
