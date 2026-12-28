require "test_helper"
require "support/sample_lesson_packs"

class LessonPack::StoppingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleLessonPacks

  setup { LegalText.write_missing }

  test "whoever leaves before the first lesson gets everything back, whatever the form says" do
    pack = bought
    assert stop(pack, number: 0), pack.errors.full_messages.to_s
    carry_out_all

    assert_equal ["stopped", members(:anna), "pupil"], [pack.reload.state, pack.stopped_by, pack.stopped_because]
    assert_equal [[40_000, "requested", members(:anna), "done"]], refunds_of(pack)
    assert_equal ["El teu paquet de classes s'ha acabat", "Devolució feta: Paquet de 10 classes particulars"], mails.last(2).map(&:subject)
    assert_match(/Et tornem 40\.000 ¥/, mails[-2].text_part.decoded)
  end

  test "with seven of ten left a member gives back the value of three, and says why" do
    pack = with_given(3)
    assert_equal 28_000, pack.value_of(7)
    assert stop(pack, number: "3", note: "Tal com vam parlar."), pack.errors.full_messages.to_s
    carry_out_all

    assert_equal [[12_000, "requested", members(:anna), "done"]], refunds_of(pack)
    assert_match(/Et tornem 12\.000 ¥.*Tal com vam parlar\./m, mails[-2].text_part.decoded)
    assert_match "12.000 ¥", mails.last.text_part.decoded
  end

  test "giving nothing back moves no money, and the note stays" do
    pack = with_given(3)
    assert stop(pack, number: 0, note: "El termini ja havia passat.")
    carry_out_all

    assert_equal ["stopped", "El termini ja havia passat.", nil], [pack.reload.state, pack.note, pack.refund_of_stop]
    assert_empty Refund.all
    assert_match(/No et tornem cap import\..*El termini ja havia passat\./m, mails.last.text_part.decoded)
  end

  test "the value of what is left is rounded up to a whole yen" do
    pack = LessonPack.of(PackOffer.new(name_ca: "Paquet", name_ja: "パック", lesson_count: 7, price: 20_000, weeks: 7), contact: contacts(:elna), teacher: contacts(:roger), language: "ca")
    pack.save!
    agree_to pack
    stripe_says "payment_intent.succeeded", pack.begin_payment("card").tap(&:start)
    4.times { assert give(pack.reload) }

    assert_equal [8_572, 2_858, 0], [3, 1, 0].map { pack.value_of it }
  end

  test "when the Casal cannot give the lessons, all that is left goes back" do
    pack = with_given(3)
    assert stop(pack, because: "casal", number: 0)
    carry_out_all

    assert_equal [[28_000, "lessons_not_given", members(:anna), "done"]], refunds_of(pack)
    assert_match(/No podem fer les classes/, mails[-2].text_part.decoded)
  end

  test "less than what is left needs a number and a note, and changes nothing without them" do
    pack = with_given(3)
    {{number: ""} => "Tria quantes classes es tornen.", {number: 8, note: "Sí"} => "Tria quantes classes es tornen.", {number: -1, note: "Sí"} => "Tria quantes classes es tornen.",
     {number: 6, note: " "} => "Escriu per què no es torna tot. L'alumne ho llegirà.", {because: "other", number: 7} => "Tria per què s'acaba el paquet."}.each do |typed, words|
      assert_not stop(pack, **typed)
      assert_equal [[words], "paid"], [pack.errors.full_messages, pack.state]
    end
    assert_not stop(pack, number: 7, note: "a" * 1001)
    assert_equal [1, "paid", "paid"], [pack.errors[:note].size, pack.state, pack.reload.state]
    assert_empty Refund.all
    assert stop(pack, number: 7)
  end

  test "a second press, a lesson marked meanwhile or money given back meanwhile stop nothing" do
    pack = with_given(3)
    seen = pack.mark_to_stop
    assert give(pack)
    assert_not stop(pack, seen:, number: 6)
    assert_equal [:changed_meanwhile], reasons(pack)

    seen = pack.mark_to_stop
    pack.last_payment.return_money "mistake", amount: 30_000, note: "Error"
    assert_not stop(pack.reload, seen:, number: 6)
    assert_equal 10_000, pack.reload.value_of(6)

    seen = pack.mark_to_stop
    assert stop(pack, seen:, number: 6)
    assert_not stop(pack, seen:, number: 6)
    assert_equal [:changed_meanwhile], reasons(pack)
    assert_equal [10_000, 30_000], pack.last_payment.refunds.map(&:amount).sort
  end

  test "after a member gave back a part, a member decides, whoever ends it and also before the first lesson" do
    [bought, with_given(3)].each do |pack|
      pack.last_payment.return_money "faulty", amount: 4_000, note: "Una classe que no va anar bé."
      pack.reload
      assert_not stop(pack, because: "casal")
      assert_not stop(pack, because: "pupil")
      assert_not stop(pack, because: "casal", number: pack.left - 1)
      assert stop(pack, because: "casal", number: pack.left - 1, note: "Una ja te l'havíem tornada."), pack.errors.full_messages.to_s
      assert_equal [4_000 * (pack.left - 1), "lessons_not_given"], pack.refund_of_stop.values_at(:amount, :reason)
    end
  end

  test "only a paid pack with lessons left can be stopped" do
    [offered, with_given(5, :private_5)].each do |pack|
      assert_not stop(pack, number: 0, note: "Prova.")
      assert_equal [:changed_meanwhile], reasons(pack)
    end
  end

  test "an expired pack that was never used is for a member to decide" do
    pack = bought
    travel_to pack.expires_on.next_day.noon
    assert_not stop(pack)
    seen = pack.mark_to_stop
    assert pack.update(expires_on: 1.week.from_now)
    assert_not stop(pack, seen:, number: 0, note: "Va caducar.")
    assert_equal [:changed_meanwhile], reasons(pack)

    travel_to pack.expires_on.next_day.noon
    assert stop(pack, number: 0, note: "Va caducar.")
    assert_empty Refund.all
  end

  test "a pack that is stopped takes no lesson, gives none back and lets the teacher and the contact go" do
    pack = with_given(3)
    assert stop(pack, number: 7, note: "Que vagi bé.")
    assert_not give(pack)
    assert_equal [:changed_meanwhile], reasons(pack)
    assert_not pack.undo_lesson(pack.lessons.first.id)
    assert_not_includes contacts(:roger).taught_packs.to_teach, pack
    assert_includes LessonPack.over, pack

    assert contacts(:elna).reload.destroy, contacts(:elna).errors.full_messages.to_s
    assert_equal ["stopped", nil, nil], pack.reload.values_at(:state, :contact_id, :note)
  end

  private

  def stop(pack, because: "pupil", seen: pack.mark_to_stop, **) = pack.stop(because:, seen:, by: members(:anna), **)
  def refunds_of(pack) = Refund.where(payment: pack.payments).map { [it.amount, it.reason, it.decided_by, it.state] }
end
