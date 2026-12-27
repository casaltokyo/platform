class Page < ApplicationRecord
  include PubliclyShown
  include Editioned
  include Addressed

  shown_as "pg"

  enum :purpose, {home: "home"}

  def needed? = purpose.present?

  private

  def shown_since = created_at
end
