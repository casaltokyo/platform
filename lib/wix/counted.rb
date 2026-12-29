# Reads a list of the old site whole, and stops when it gave another number than it says that it has.
module Wix::Counted
  Stopped = Class.new(StandardError)

  private

  def whole(name, *, key: "id")
    list = @gateway.public_send(name, *)
    there = list.items.pluck(key).uniq.size
    again = list.items.size - there
    # Some lists have no total. What is there twice shows in all of them.
    total = list.total || there
    raise Stopped, "The old site has #{total} #{name.to_s.humanize(capitalize: false)} and gave #{there}#{", #{again} of them twice" if again > 0}" unless there == total && again.zero?

    @counts[name] = there
    list.items
  end
end
