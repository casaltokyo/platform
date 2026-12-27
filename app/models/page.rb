class Page < ApplicationRecord
  include PubliclyShown
  include Editioned
  include Addressed

  shown_as "pg"

  enum :purpose, {home: "home"}

  validates :hidden_at, absence: {message: ->(*) { I18n.t "gestio.refusals.needed" }}, if: :purpose

  before_destroy :stay_if_needed, prepend: true

  # Its address is the start of the site.
  def move_to(new_path, **)
    return super unless home? && path && Address.normalize_value_for(:path, new_path) != path

    refuse path, :home
  end

  private

  def shown_since = created_at

  def stay_if_needed
    return unless purpose

    errors.add :base, :needed, message: I18n.t("gestio.refusals.needed")
    throw :abort
  end
end
