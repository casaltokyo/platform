require "support/sample_bookings"
require "support/sample_conversations"
require "support/sample_expenses"

# A record for each kind of notice, with invented people and words in every field that could reach Discord.
module SampleBoardNotices
  include SampleExpenses
  include SampleBookings
  include SampleConversations

  # Who somebody is, or what they wrote.
  SECRETS = ["Persona Prova", "Mercè", "Anna", "Bernat", "@example.com", "600 000 000", "Botiga de prova", "Gots i plats", "Vull saber", "Estic malalta", "Cacauets", "Pau Inventat"]

  SAMPLES = {
    "activity_cancelled" => -> { activities(:chestnuts).tap { it.cancel by: members(:anna) } },
    "calendar_repair" => -> { CalendarRepair.create!(google_calendar: GoogleCalendar.create!(name: "board"), repaired: [{title: "Sopar amb la Mercè", how: "added"}]) },
    "course_called_off" => -> { activities(:chestnuts).tap { it.update! cancelled_at: Time.current } },
    "course_goes_ahead" => -> { activities(:chestnuts).tap { it.update! kind_name: "course", goes_ahead_at: Time.current } },
    "details" => -> { activities(:chestnuts) },
    "donation" => -> { given_by_somebody },
    "expense_sent" => -> { sent(note: "Va pagar la Mercè") },
    "guest_notice" => -> { mail_to_guests },
    "guest_notice_tomorrow" => -> { mail_to_guests },
    "incident" => -> { Incident.leave(ArgumentError.new("persona@example.com"), key: "x", kind: "mail_job") && Incident.find_by!(key: "x") },
    "late_message" => -> { conversation("Vull saber els preus").tap { it.update! late_from: 1.day.ago } },
    "message" => -> { conversation("Vull saber els preus") },
    "payment_returned" => -> { payment_of_somebody },
    "photos_sent" => -> { activities(:walk).tap { |walk| photos(:path).dup.tap { it.assign_attributes held_at: Time.current, in_gallery: false }.save!(validate: false) } },
    "recap" => -> { activities(:chestnuts) },
    "refund_list" => -> { payment_of_somebody.payable.activity.tap { it.reload.cancel by: members(:anna) } },
    "refund_request" => -> { payment_of_somebody.then { |payment| payment.payable.refund_requests.create!(payment:, amount: 1_000, reason: "Estic malalta") } },
    "save_the_date" => -> { activities(:chestnuts) },
    "sold_out" => -> { sold_out },
    "task_due" => -> { Task.create!(name: "Comprar castanyes", details: "Pregunta-ho a la Mercè", role: "Pau Inventat", due_on: Date.current) }
  }

  private

  def subject_of(kind) = instance_exec(&SAMPLES.fetch(kind))

  # Alone, without those that its subject made by itself.
  def notice_of(kind, subject = subject_of(kind), **)
    BoardNotice.delete_all
    BoardNotice.create!(kind:, subject:, **)
  end

  def mail_to_guests = GuestNotice.create_with(body_ca: "Pregunteu per la Mercè.").find_or_create_by!(activity: activities(:chestnuts), kind: "reminder")

  def sold_out
    LegalText.write_missing
    activity = activities(:chestnuts)
    activity.update! places: activity.places - Activity::Capacity.of(activity).places_left + 1
    confirmed
    activity.reload
  end

  def payment_of_somebody
    LegalText.write_missing
    booking = confirmed
    assert booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna))
    booking.payments.sole
  end

  def given_by_somebody
    donation = Donation.create!(amount: 3000, language: "ca", name: "Persona Prova", email_address: "persona@example.com", contact: contacts(:roger))
    donation.payments.create!(amount: 3000, accepts: ["card"], way: "card", status: "succeeded", state: "done", received_at: Time.current, due_at: Time.current)
  end

  def send_notices = perform_enqueued_jobs(only: [CarryOutJob, UnfinishedWorkJob], except: nil) { UnfinishedWorkJob.perform_later }
end
