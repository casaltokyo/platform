# Tests run without it, and what depends on it asks for it.
module ForgeryProtection
  private

  def protect_from_forgery
    before = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = before
  end
end
