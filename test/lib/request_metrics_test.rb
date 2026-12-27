require "test_helper"
require "request_metrics"

class RequestMetricsTest < ActiveSupport::TestCase
  Client = Struct.new(:sent) do
    def send_json(metric) = sent << metric
  end

  test "requests are counted, except the health check" do
    client = Client.new([])
    metrics = RequestMetrics.new(->(_env) { [200, {}, []] }, {client:})

    assert_equal 200, metrics.call("PATH_INFO" => "/up").first
    assert_empty client.sent

    assert_equal 200, metrics.call("PATH_INFO" => "/").first
    assert_equal [200], client.sent.pluck(:status)
  end
end
