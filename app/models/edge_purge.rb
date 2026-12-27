# A tag that waits to be purged at Cloudflare. It is written in the transaction of the change that
# asks for it, and EdgeRequest takes it along when a request may leave.
class EdgePurge < ApplicationRecord
  # More tags than this become one purge of all the pages, or of all the files.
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

    # For what the clock changes. The tag is not sent before that second. Written down while the public
    # site is off too, because it can be on by then.
    def ask_at(time, tags) = wait_for(tags, at: time, reason: "clock")

    # Also while the public site is off, for the moment it goes off.
    def ask_for_everything = wait_for([EdgeTags::SITE, EdgeTags::FILES], at: Time.current, reason: "change")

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
        clock.due.delete_all unless Part.on?(:public_site)
        rows = due.order(:due_at).partition(&:clock?).flatten
        next if rows.empty?

        by_clock = !EdgeRequest.room_for_another?
        next if by_clock && !(rows.first.clock? && EdgeRequest.room_for_another?(by_clock: true))

        tags = tags_to_send(rows)
        sent = rows.select { sent_as it.tag, tags }
        where(id: sent.map(&:id)).delete_all

        asked = sent.reject(&:closing?).map { sent_as it.tag, tags }.uniq
        close asked if asked.any?
        EdgeRequest.create! tags:, by_clock:
      end
    end

    private

    def tags_to_send(rows)
      tags = rows.map(&:tag).uniq
      whole = tags.group_by { EdgeTags.all_like it }.select { |all, some| some.size > MOST_TAGS || some.include?(all) }.keys
      tags.map { sent_as(EdgeTags.all_like(it), whole) || it }.uniq.first(EdgeRequest::MOST_TAGS)
    end

    # The tag among these that purges what this one does, or nil.
    def sent_as(tag, tags) = [EdgeTags.all_like(tag), tag].find { it.in? tags }

    # A later closing purge does the work of an earlier one.
    def close(tags)
      where(id: closing.select { sent_as it.tag, tags }.map(&:id)).delete_all
      wait_for tags, at: CLOSING_AFTER.from_now, reason: "closing"
    end

    # In a transaction, so that no job finds the list empty and ends between the look and the writing.
    def wait_for(tags, at:, reason:)
      transaction do
        # A tag that is already waiting for this moment covers this change too: the request that takes
        # it leaves after this transaction.
        waiting = where(tag: tags, reason:, due_at: (reason == "change") ? ..at : at).pluck(:tag)
        new_tags = tags - waiting
        next if new_tags.empty?

        # The job of a tag that is already due comes back until none is left, and one job is enough for
        # all the tags of a later moment.
        job_exists = (at <= Time.current) ? due.exists? : exists?(due_at: at)
        insert_all! new_tags.map { {id: SecureRandom.uuid_v7(extra_timestamp_bits: 12), tag: it, reason:, due_at: at} }
        ActiveRecord.after_all_transactions_commit { EdgePurgeJob.set(wait_until: at).perform_later } unless job_exists
      end
    end
  end
end
