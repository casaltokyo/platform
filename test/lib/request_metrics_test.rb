require "test_helper"
require "open3"
require "request_metrics"

class RequestMetricsTest < ActiveSupport::TestCase
  Client = Struct.new(:sent) do
    def send_json(metric) = sent << metric
  end

  test "the server counts requests when it has an exporter" do
    assert_includes middleware("PROMETHEUS_EXPORTER_HOST" => "localhost"), "use RequestMetrics"
    assert_not_includes middleware({}), "use RequestMetrics"
  end

  test "requests are counted, except the health check" do
    client = Client.new([])
    metrics = RequestMetrics.new(->(_env) { [200, {}, []] }, {client:})

    assert_equal 200, metrics.call("PATH_INFO" => "/up").first
    assert_empty client.sent

    assert_equal 200, metrics.call("PATH_INFO" => "/").first
    assert_equal [200], client.sent.pluck(:status)
  end

  private

  def middleware(env)
    output, status = Open3.capture2e(env, "bin/rails", "middleware", chdir: Rails.root.to_s)
    assert_predicate status, :success?, output
    output
  end
end
