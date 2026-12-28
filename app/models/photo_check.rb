# Somebody has looked at a photo or a video of an activity and none of those who do not want to appear is in it. It
# counts until one more of them does not want to.
#
# Every use of a photo asks here before it is public: a gallery, a text of an activity, a post, an issue of the
# newsletter and the drafts for the social networks. PhotoCheck.missing gives those that nobody has done yet.
class PhotoCheck < ApplicationRecord
  belongs_to :activity
  belongs_to :photo, optional: true
  belongs_to :checked_by, class_name: "Member"

  attribute :people, default: -> { [] }

  # A block with a video, which has no row of its own when the video is somewhere else.
  attr_accessor :block
  attr_writer :search

  validates :video, presence: true, unless: :photo

  class << self
    # What a form sends to say which photo or video it showed.
    def key_of(shown) = shown.is_a?(Photo) ? shown.id : shown.source

    # shown is a Photo, or a Block::Video. A photo of the album of an activity is of that one, whatever the activity
    # that uses it.
    def of(activity, shown)
      return find_or_initialize_by(activity: shown.activity || activity, photo: shown) if shown.is_a? Photo

      find_or_initialize_by(activity:, video: shown.source).tap { it.block = shown }
    end

    # Those that somebody still has to do. activity is what these are of when they do not say so themselves. A photo
    # that nobody has said to be of an activity needs none.
    def missing(shown, activity: nil)
      of_all(activity, shown).select(&:needed?)
    end

    # keys are those of the people that the member had on the page. One of a page that is old enough can name
    # somebody who is not among them any more.
    def pass(activity, shown, keys, by:)
      transaction do
        of_all(activity, Array(shown)).select(&:needed?).each do |check|
          check.update! people: check.people | (keys & check.refusals.map(&:key)), checked_by: by
        end
      end
    end

    private

    # As of for each of them, but a gallery has hundreds.
    def of_all(activity, shown)
      photos = shown.grep(Photo)
      ActiveRecord::Associations::Preloader.new(records: photos, associations: {album: :activity}).call
      done = where(photo: photos).index_by { [it.activity_id, it.photo_id] }
      searches = Hash.new { |all, one| all[one] = Activity::RefusalSearch.new(one) }

      shown.select { activity || (it.is_a?(Photo) && it.activity) }.map do |one|
        whose = (one.activity if one.is_a?(Photo)) || activity
        check = one.is_a?(Photo) ? done[[whose.id, one.id]] || new(activity: whose, photo: one) : of(activity, one)
        check.association(:photo).target = one if one.is_a?(Photo)
        check.search = searches[whose]
        check
      end
    end
  end

  def shown = photo || block

  def refusals = @_refusals ||= search.since(uploaded_at)

  # Those that nobody has looked for in it yet.
  def missing = @_missing ||= refusals.reject { it.key.in? people }
  def needed? = missing.any?

  private

  def search = @search ||= Activity::RefusalSearch.new(activity)

  # Nobody knows when a video that is somewhere else was made.
  def uploaded_at = photo ? photo.created_at : (block.site_file&.created_at || Time.current)
end
