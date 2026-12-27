require "webmock/minitest"
WebMock.disable_net_connect! allow_localhost: true

module OutsideServices
  extend ActiveSupport::Concern

  included do
    setup { Fake.reset }
  end

  # The block runs as on the server: the real classes answer, with only these keys.
  def on_the_server(**keys, &)
    before = Rails.configuration.x.live_services
    Rails.configuration.x.live_services = true
    with_keys(**keys, &)
  ensure
    Rails.configuration.x.live_services = before
  end

  def with_keys(**keys)
    before = Rails.application.credentials
    Rails.application.credentials = ActiveSupport::InheritableOptions.new(keys)
    yield
  ensure
    Rails.application.credentials = before
  end
end
