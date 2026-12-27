class Page < ApplicationRecord
  include PubliclyShown
  include Editioned
  include Addressed
  include Importable

  shown_as "pg"
  has_settings :path

  enum :purpose, {home: "home"}

  def needed? = purpose.present?

  private

  def shown_since = created_at
end
