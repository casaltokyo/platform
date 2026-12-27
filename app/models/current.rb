class Current < ActiveSupport::CurrentAttributes
  attribute :session
  # See Sensitive.
  attribute :sensitive_reads, default: -> { Set.new }

  delegate :identity, to: :session, allow_nil: true
  delegate :member, to: :identity, allow_nil: true
end
