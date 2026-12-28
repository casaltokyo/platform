# Writes down each child whose data was read to make an answer, before the answer leaves. No controller
# has to ask for it: Child notes who was read by itself, and so does Attendee, which holds a copy of a saved child or
# the child of a guest.
module RecordedAccess
  extend ActiveSupport::Concern

  # Nobody knows who is asking.
  Unknown = Class.new(StandardError)

  private

  # Here and not in a callback, which would not run after one that answers before the action.
  def process_action(*)
    super
    minors = Attendee.where(id: Current.sensitive_reads.grep(Attendee).map(&:id)).select(&:child?)
    copies, guests = minors.partition(&:child_id)
    guests.select! { it[:name] || it[:allergies] }
    read = Current.sensitive_reads.grep(Child).map(&:id)
    # One that was deleted has nothing left to open.
    children = Child.where(id: read + copies.map(&:child_id)).to_a
    return if children.empty? && guests.empty?

    known = Current.identity || @personal_link || (read.empty? && minors.all? { own_booking? it.booking })
    raise Unknown, "A child was read for somebody who is not known" unless known

    record_access_to children + guests
  end

  # Whether the browser may see this booking without anybody signed in.
  def own_booking?(_booking) = false

  def record_access_to(children)
    # A redirect has no type yet.
    exported = !response.media_type.in?([nil, "text/html", "text/vnd.turbo-stream.html"])
    # Whoever has just deleted their account has no identity any more.
    AccessRecord.keep children, member: Current.member, identity: Identity.find_by(id: Current.identity), personal_link: @personal_link, exported:
  end
end
