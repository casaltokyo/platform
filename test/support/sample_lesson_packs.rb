require "support/paying"

# Packs of the teacher Roger for the pupil Elna, unless the test says otherwise.
module SampleLessonPacks
  include Paying

  private

  def offered(pack_offer = :private_10, **)
    LessonPack.of(pack_offers(pack_offer), contact: contacts(:elna), teacher: contacts(:roger), language: "ca", offered_by: members(:anna), **).tap(&:save!)
  end

  def agree_to(pack) = pack.go_to_pay(seen: pack.total, consent: Consent.read_in(pack.questions(nil)))

  def paying_pack(...)
    offered(...).tap { assert agree_to(it), it.errors.full_messages.to_s }.begin_payment("card").tap(&:start)
  end

  def bought(...)
    payment = paying_pack(...)
    stripe_says "payment_intent.succeeded", payment
    payment.payable.reload.tap { assert_predicate it, :paid? }
  end

  def with_given(number, ...)
    bought(...).tap { |pack| number.times { assert give(pack), pack.errors.full_messages.to_s } }
  end

  def give(pack, given_on: Date.current, seen: pack.left, by: members(:anna), **) = pack.mark_lesson(given_on:, seen:, by:, **)

  def teacher_link(teacher = contacts(:roger), **)
    teacher.links_to_tasks.create!(task: "lessons", person: teacher.label, expires_at: 1.month.from_now, added_by: members(:anna), **)
  end

  def reasons(pack) = pack.errors.details[:base].pluck(:error)
end
