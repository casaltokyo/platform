# Lets the server answer only as many pictures as the test says. With a slow network instead, a busy
# computer could finish them all before the test leaves the page.
module HeldUploads
  mattr_accessor :turns
  [Gestio::PhotosController, Open::PhotoUploadsController].each { |controller| controller.prepend_before_action(only: :create) { HeldUploads.turns&.pop } }

  def before_teardown
    super
  ensure
    let_all_through
    HeldUploads.turns = nil
  end

  private

  def hold_uploads(after:)
    HeldUploads.turns = Thread::Queue.new
    let_through after
  end

  def let_through(pictures) = pictures.times { HeldUploads.turns << true }

  def let_all_through = HeldUploads.turns&.close
end
