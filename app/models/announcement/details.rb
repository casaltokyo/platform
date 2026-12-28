module Announcement::Details
  extend ActiveSupport::Concern

  LONGEST_ORGANIZATION = 100
  LONGEST_LINK = 500
  # Members approve the address that they read, so it has nothing that hides where it leads: no name before an @,
  # no letters in the domain that look like others, and nothing invisible.
  # Without /i, which takes the letters ſ and K (the sign of kelvin) for an s and a k.
  LINK = %r{\A[Hh][Tt][Tt][Pp][Ss]?://[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(:\d+)?([/?#][^\s\p{C}\p{Z}]*)?\z}

  included do
    normalizes :organization, with: -> { it.unicode_normalize(:nfkc).squish.presence }
    normalizes :link, with: -> { it.strip.presence&.then { |link| link.include?("://") ? link : "https://#{link}" } }

    validates :organization, presence: true, length: {maximum: LONGEST_ORGANIZATION}
    validates :link, format: {with: LINK, message: :not_a_web_address}, length: {maximum: LONGEST_LINK}, allow_nil: true
  end
end
