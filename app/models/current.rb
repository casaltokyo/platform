class Current < ActiveSupport::CurrentAttributes
  attribute :session

  delegate :identity, to: :session, allow_nil: true
  delegate :member, to: :identity, allow_nil: true
end
