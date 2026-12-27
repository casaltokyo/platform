# The tests keep no cache, so no limit is ever reached. In this block the limits count.
module RateLimits
  def with_rate_limits
    counter = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.define_singleton_method(:increment) { |*args, **options| counter.increment(*args, **options) }
    yield
  ensure
    ActionController::Base.cache_store.singleton_class.remove_method :increment
  end
end
