# For whoever does not want to appear in photos. The page about photos shows the form in a frame. The answer
# is the same for everybody: it says nothing about what is stored for an address.
class Open::PhotoRefusalsController < Open::BaseController
  include SpamGuarded

  guarded_against_spam only: :create

  def new
    @refusal = PhotoRefusal.new
  end

  def create
    return try_again if asked.invalid?

    asked.save! unless asked.repeated?
    redirect_to photo_refusal_path, status: :see_other
  end

  def show
  end

  private

  def asked = @refusal ||= PhotoRefusal.new(params.expect(photo_refusal: %i[email_address name]).merge(source: "photo_page"))

  def try_again(reason = nil)
    asked
    flash.now[:alert] = reason
    render :new, status: :unprocessable_content
  end

  def too_many_tries = redirect_to(new_photo_refusal_path, status: :see_other, alert: t("open.too_many_tries"))
end
