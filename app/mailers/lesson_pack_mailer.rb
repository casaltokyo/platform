# In the language of the pack. LessonPack::Message decides which one leaves and tries again when it fails.
class LessonPackMailer < ApplicationMailer
  # Whoever has a pack keeps it while the part is off.
  self.part = nil

  helper ActivitiesHelper, BookingsHelper, LanguageHelper, LessonPacksHelper, ApplicationHelper
  include ActionView::Helpers::NumberHelper
  include ActivitiesHelper
  include BookingsHelper
  include LessonPacksHelper
  include AttachesOrderDetails
  include WritesAboutRefunds

  before_action { @lesson_pack, @payment = params.values_at(:lesson_pack, :payment) }
  around_action(prepend: true) { |mailer, action| I18n.with_locale(mailer.params[:lesson_pack].language, &action) }

  def offer = write
  def confirmation = write

  # The offer was taken back, or the pack had expired, while the money was on its way.
  def payment_returned
    look_up_refund
    write
  end

  def stopped
    pack, refund = params.values_at(:lesson_pack, :refund)
    @intro = t(".because.#{pack.stopped_because}")
    # What was paid before this platform goes back by hand, if at all: only the note can say it.
    @money = refund ? t(".goes_back", amount: yen(refund.amount)) : (t(".nothing") unless pack.paid_before_platform?)
    write template_name: "stopped"
  end

  private

  def what = @lesson_pack.title
  def what_label = t("lesson_pack_mailer.refunded.what")

  def write(template_name: "lesson_pack", **)
    attach_order_details if @payment
    return unless @lesson_pack.email_address && PostmarkGateway.reaches?(@lesson_pack.email_address)

    mail to: @lesson_pack.email_address, template_name:, **
  end

  def what_was_ordered
    {
      "bookings.details.who" => [name_for_order_details(@lesson_pack.name), @lesson_pack.email_address].compact,
      "lesson_packs.rows.what" => [pack_in_words(@lesson_pack)],
      "lesson_packs.rows.when" => ([pack_ends(@lesson_pack), t("lesson_packs.rows.agreed_days")] unless @refund)
    }
  end

  def order_details_texts = "lesson_pack_mailer.order_details"
end
