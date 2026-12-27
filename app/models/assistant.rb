# The AI, which writes proposals. Each thing it is asked to do is a class of its own in this folder: see
# Assistant::Task.
module Assistant
  # These people and families never go to the AI. By name, so that it holds from the day each of these
  # models is written.
  OFF_LIMITS = %w[Address Attendee Booking Child ClassRequest Consent Contact Donation Family GuestList Identity LessonPack Member PhotoRefusal RefundRequest Subscription]

  PLAIN = [Date, FalseClass, NilClass, Numeric, String, Symbol, Time, TrueClass]

  class << self
    def task(purpose) = const_get(purpose.to_s.camelize)

    def off_limits?(model) = model.ancestors.grep(Class).any? { it.name.to_s.split("::").intersect? OFF_LIMITS }

    # A record would bring along everything it holds.
    def check_plain(value)
      case value
      when Hash then value.each_value { check_plain it }
      when Array then value.each { check_plain it }
      when *PLAIN then value
      else raise ArgumentError, "The assistant takes plain values, not a #{value.class.name}"
      end
    end
  end
end
