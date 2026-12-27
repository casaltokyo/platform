# Writes down each child whose data was read to make an answer, before the answer leaves. No controller
# has to ask for it: Child notes who was read by itself.
module RecordedAccess
  extend ActiveSupport::Concern

  # Nobody knows who is asking.
  Unknown = Class.new(StandardError)

  private

  # Here and not in a callback, which would not run after one that answers before the action.
  def process_action(*)
    super
    # One that was deleted has nothing left to open.
    children = Child.where(id: Current.sensitive_reads.grep(Child).map(&:id)).to_a
    record_access_to children if children.any?
  end

  def record_access_to(children)
    raise Unknown, "A child was read for somebody who is not known" unless Current.identity || @personal_link

    # A redirect has no type yet.
    exported = !response.media_type.in?([nil, "text/html", "text/vnd.turbo-stream.html"])
    AccessRecord.keep children, member: Current.member, identity: Current.identity, personal_link: @personal_link, exported:
  end
end
