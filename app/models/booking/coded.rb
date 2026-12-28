# A booking with a code for a cheaper ticket.
module Booking::Coded
  extend ActiveSupport::Concern

  included do
    # As the person typed it.
    attr_accessor :code
  end

  def ticket_code = pieces.grep(Attendee).filter_map(&:ticket_code).first

  private

  # Inside the transaction that takes the places, so two people never get the last use. without is the booking that
  # this one comes instead of.
  def use_code(without:)
    typed = TicketCode.normalize_value_for(:code, code.to_s) or return true
    found = activity.ticket_codes.usable.find_by(code: typed) or return refuse(:code_unknown)
    return refuse(:code_used_up) if found.left(without:).zero?

    ticket = attendees.max_by { found.saves it.full_price }
    return refuse(:code_saves_nothing) if ticket.nil? || found.saves(ticket.full_price).zero?

    ticket.ticket_code = found
    true
  end
end
