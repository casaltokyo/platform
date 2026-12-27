module Fake::Recorder
  extend ActiveSupport::Concern

  mattr_reader :fakes, default: []

  included { Fake::Recorder.fakes << self }

  class_methods do
    # Each entry is the name of the call and what it was given.
    def sent = @_sent ||= []

    # Every call raises the error until reset, or until this is called with nil.
    def fail_with(error)
      @failure = error
    end

    def failure = @failure

    def reset
      @_sent = @failure = nil
    end
  end

  private

  def record(call, **details)
    raise self.class.failure if self.class.failure
    self.class.sent << {call:, **details}
  end
end
