# The two months in which a member gets the new messages of the inbox. The first turn of a year is that of
# February, and the last one ends in January.
class DutyTurn < ApplicationRecord
  MONTHS = 2

  belongs_to :member

  class << self
    def beginning_on(date) = date.beginning_of_month.then { it.month.even? ? it : it.prev_month }

    def current = find_by(starts_on: beginning_on(Date.current))

    # Nobody, when that member has left the board.
    def member = Member.current.find_by(id: current&.member_id)
  end

  def ends_on = starts_on.next_month(MONTHS).prev_day
end
