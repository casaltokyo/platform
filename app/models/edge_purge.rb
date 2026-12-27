# A tag that waits to be purged at Cloudflare. It is written in the transaction of the change that
# asks for it, and EdgeRequest takes it along when a request may leave.
class EdgePurge < ApplicationRecord
  # More tags than this become one purge of the whole site.
  MOST_TAGS = 400

  # A page that was rendering during the save may reach Cloudflare after the first purge.
  CLOSING_AFTER = 30.seconds

  enum :reason, %w[change clock closing].index_by(&:itself)

  scope :due, -> { where(due_at: ..Time.current) }

  class << self
    # While the public site is off, nothing is stored.
    def ask(tags)
      wait_for tags, at: Time.current, reason: "change" if Part.on?(:public_site) && !EdgeTags.importing
    end

    # For what the clock changes. The tag is not sent before that second.
    def ask_at(time, tags)
      wait_for tags, at: time, reason: "clock" if Part.on?(:public_site)
    end

    # Also while the public site is off, for the moment it goes off.
    def ask_for_everything = wait_for([EdgeTags::SITE], at: Time.current, reason: "change")

    # For an import, which would otherwise ask once for each record. What the clock changes later is
    # still written down.
    def once_for_everything(&)
      EdgeTags.set(importing: true, &)
    ensure
      ask [EdgeTags::SITE]
    end

    # One request at most, and none without a turn.
    def send_due
      transaction do
        rows = due.order(:due_at).partition(&:clock?).flatten
        next if rows.empty?

        turn_free = EdgeRequest.turn_free?
        may_leave = turn_free || (rows.first.clock? && EdgeRequest.clock_turn_free?)
        next unless may_leave

        tags = tags_to_send(rows)
        everything = tags.include? EdgeTags::SITE
        sent = everything ? rows : rows.select { it.tag.in? tags }
        where(id: sent.map(&:id)).delete_all

        asked = sent.reject(&:closing?).map(&:tag).uniq
        close everything ? tags : asked if asked.any?
        EdgeRequest.create! tags:, by_clock: !turn_free
      end
    end

    private

    def tags_to_send(rows)
      tags = rows.map(&:tag).uniq
      (tags.size > MOST_TAGS || tags.include?(EdgeTags::SITE)) ? [EdgeTags::SITE] : tags.first(EdgeRequest::MOST_TAGS)
    end

    # A later closing purge does the work of an earlier one.
    def close(tags)
      (tags.include?(EdgeTags::SITE) ? closing : closing.where(tag: tags)).delete_all
      wait_for tags, at: CLOSING_AFTER.from_now, reason: "closing"
    end

    def wait_for(tags, at:, reason:)
      # A tag that is already waiting for this moment covers this change too: the request that takes it
      # leaves after this transaction.
      waiting = where(tag: tags, reason:, due_at: (reason == "change") ? ..at : at).pluck(:tag)
      new_tags = tags - waiting
      return if new_tags.empty?

      # The job of a tag that is already due comes back until none is left.
      job_exists = at <= Time.current && due.exists?
      now = Time.current
      insert_all! new_tags.map { {id: SecureRandom.uuid_v7(extra_timestamp_bits: 12), tag: it, reason:, due_at: at, created_at: now, updated_at: now} }
      ActiveRecord.after_all_transactions_commit { EdgePurgeJob.set(wait_until: at).perform_later } unless job_exists
    end
  end
end
