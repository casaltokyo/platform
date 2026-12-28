# Lets the server answer only as many pictures as the test says. With a slow network instead, a busy
# computer could finish them all before the test leaves the page.
module HeldUploads
  Gestio::PhotosController.class_attribute :turns, instance_writer: false
  Gestio::PhotosController.before_action(only: :create) { turns&.pop }

  def before_teardown
    super
  ensure
    let_all_through
    Gestio::PhotosController.turns = nil
  end

  private

  def hold_uploads(after:)
    Gestio::PhotosController.turns = Thread::Queue.new
    let_through after
  end

  def let_through(pictures) = pictures.times { Gestio::PhotosController.turns << true }

  def let_all_through = Gestio::PhotosController.turns&.close
end
