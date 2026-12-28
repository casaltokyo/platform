# The AI, which writes proposals. Each thing it is asked to do is a class of its own in this folder: see
# Assistant::Task.
module Assistant
  # These people and families never go to the AI. By name, so that it holds from the day each of these
  # models is written.
  OFF_LIMITS = %w[Address Attendee Booking Child ClassRequest Consent Contact ContactMessage Delivery Donation Family GuestList Identity Lesson LessonPack Member PastSale Payment PhotoRefusal PhotoSender PhotoUpload Refund RefundRequest Reimbursement Subscription SubscriptionRequest SuppressionUpdate]

  PLAIN = [Date, FalseClass, NilClass, Numeric, String, Symbol, Time, TrueClass]

  class << self
    def task(purpose)
      task = const_get(purpose.to_s.camelize, false)
      raise ArgumentError, "#{task} is not a task" unless task.is_a?(Class) && task < Assistant::Task && task.purpose == purpose.to_s

      task
    end

    # A name that was read here can be in any of the texts, and nobody would see it there.
    def check_nobody_was_read
      raise ArgumentError, "The assistant is not asked where the data of a child was read" if Current.sensitive_reads.any?
    end

    def off_limits?(model) = model.ancestors.grep(Class).any? { it.name.to_s.split("::").intersect? OFF_LIMITS }

    def check_plain(value)
      case value
      when Hash then value.each { |pair| check_plain pair }
      when Array then value.each { check_plain it }
      when *PLAIN then value
      else raise ArgumentError, "The assistant takes plain values, not a #{value.class.name}"
      end
    end
  end
end
