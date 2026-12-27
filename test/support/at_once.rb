module AtOnce
  private

  # What the block gives in each of two threads that start together, each with a connection of its own. The
  # test needs use_transactional_tests = false, and cleans up what it writes. The block gets 0 or 1.
  def at_once
    barrier = Concurrent::CyclicBarrier.new(2)
    threads = Array.new(2) do |number|
      Thread.new do
        Rails.application.executor.wrap do
          barrier.wait
          yield number
        end
      end
    end
    threads.map(&:value)
  end
end
