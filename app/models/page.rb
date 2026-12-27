class Page < ApplicationRecord
  include PubliclyShown
  include Editioned
  include Addressed
  include Importable

  shown_as "pg"
  has_settings :path

  enum :purpose, {contact: "contact", home: "home"}

  def needed? = purpose.present?
  def why_needed = I18n.t(purpose, scope: "gestio.refusals.needed.page", locale: :ca)
  def below_text = ("open/contact_messages/invitation" if contact?)

  private

  def shown_since = created_at
end
