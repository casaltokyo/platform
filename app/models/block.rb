# A piece of an edition. Each kind is a class in app/models/block, with a view for visitors in
# app/views/blocks and one for the editor in app/views/gestio/blocks. FIELDS are those that the editor sends.
class Block < ApplicationRecord
  include PubliclyShown

  KINDS = %w[text]

  belongs_to :edition, inverse_of: :blocks

  # The editor gives it one before the block is saved.
  validates :id, format: /\A\h{8}(-\h{4}){3}-\h{12}\z/, allow_nil: true

  # Here and not in Block::Text, so that all the blocks of a page are loaded together.
  has_rich_text :body

  before_save -> { raise ActiveRecord::ReadOnlyRecord, "What was published does not change" }, unless: -> { edition.draft? }

  scope :shown, -> { where(hidden: false) }

  class << self
    def of_kind(kind) = const_get(KINDS.fetch(KINDS.index(kind.to_s)).camelize, false)
    def kind = name.demodulize.underscore
    def new_id = SecureRandom.uuid_v7(extra_timestamp_bits: 12)
  end

  delegate :kind, to: :class

  # It changes only in a draft, which no page shows. Publishing purges the pages of the owner.
  def edge_tags = []

  def copy_to(edition) = dup.tap { it.assign_attributes id: self.class.new_id, edition: }

  # Visitors do not get an empty place.
  def nothing_to_show? = false
end
