class Page < ApplicationRecord
  include PubliclyShown
  include Editioned
  include Addressed
  include Importable

  shown_as "pg"
  has_settings :path

  enum :purpose, {contact: "contact", donations: "donations", home: "home"}

  def needed? = purpose.present?
  def needed_because = "page_#{purpose}"
  def below_text = ("open/contact_messages/invitation" if contact?)
  def in_text = ("open/donations/invitation" if donations?)

  private

  def shown_since = created_at
end
