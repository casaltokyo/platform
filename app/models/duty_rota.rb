# The turns from the current one on, as the page of the workspace shows and changes them. The board chooses the first
# ones, and the others repeat their order by themselves.
class DutyRota
  Conflict = Class.new(StandardError)

  SHORTEST = 6

  class << self
    # Each day, so that the rota never ends, and nobody who has left the board is in it.
    def continue
      return if DutyTurn.none?

      DutyTurn.transaction do
        rota = new
        DutyTurn.where(starts_on: rota.beginnings).where.not(member: Member.current).delete_all
        rota.beginnings.each { rota.fill it }
      end
    end
  end

  # A year, and one turn more than there are members: when one ends, the others still name everybody who takes part.
  def beginnings
    first = DutyTurn.beginning_on(Date.current)
    @_beginnings ||= Array.new([Member.current.count + 1, SHORTEST].max) { first.next_month(it * DutyTurn::MONTHS) }
  end

  def turns = beginnings.map { |starts_on| saved[starts_on] || DutyTurn.new(starts_on:) }

  def mark = turns.map { "#{it.starts_on} #{it.member_id}" }.join(",")

  # members holds the identifier of a member by the first day of the turn. An empty one is chosen by the order.
  def save(members, seen:)
    DutyTurn.transaction do
      raise Conflict unless mark == seen

      # Also those after the last one that is shown, from when there were more members.
      DutyTurn.where(starts_on: beginnings.first..).delete_all
      beginnings.each do |starts_on|
        member = Member.current.find_by(id: members[starts_on.iso8601])
        DutyTurn.create!(starts_on:, member:) if member
      end
      self.class.continue
    end
    @_saved = nil
  end

  # With whoever of the rota has not had one for longest, and nobody twice in a row if there is another. Who had turns
  # before it was chosen has none again.
  def fill(starts_on)
    return if DutyTurn.exists?(starts_on:)

    last_turns = DutyTurn.where(member: Member.current, starts_on: beginnings.first..).group(:member_id).maximum(:starts_on)
    neighbours = DutyTurn.where(starts_on: [starts_on.prev_month(DutyTurn::MONTHS), starts_on.next_month(DutyTurn::MONTHS)]).pluck(:member_id)
    member_id, = last_turns.except(*neighbours).min_by(&:last) || last_turns.first
    DutyTurn.create! starts_on:, member_id: member_id if member_id
  end

  private

  def saved = @_saved ||= DutyTurn.where(starts_on: beginnings).includes(:member).index_by(&:starts_on)
end
