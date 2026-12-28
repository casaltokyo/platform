# Who took one of the lists of what changed since a moment out of the platform, as a file.
class ChangesExport < ApplicationRecord
  belongs_to :member

  enum :list, ChangesSince::LISTS.index_by(&:itself), validate: true, scopes: false, instance_methods: false

  validates :since, presence: true, comparison: {less_than: -> { Time.current }, message: ->(*) { I18n.t("gestio.changes_exports.refusals.in_the_future", locale: :ca) }, allow_nil: true}

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def self.forget_old = where(created_at: ..Retention::PARTICIPATION.ago).delete_all

  # The file, once it is written down who takes it. Nil when there was no such list or moment.
  def take
    return unless valid?

    rows = ChangesSince.new(since).list(list)
    update! number: rows.size
    ChangesSince::Spreadsheet.new(list, rows).to_s
  end
end
