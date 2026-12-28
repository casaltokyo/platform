# How far one line is. Below 60% of what has to be justified the line is lost, and below 80% the grant is cut in
# the same proportion. All in euros. The amounts are nil until a member types them.
class GrantReport::Progress < Data.define(:to_justify, :granted, :spent)
  LOST_BELOW = BigDecimal("0.6")
  WHOLE_FROM = BigDecimal("0.8")
  LIMITS = [LOST_BELOW, WHOLE_FROM]

  def share = to_justify && spent / to_justify

  # Rounded up, so that spending it is enough.
  def missing_to(limit) = [(to_justify * limit).ceil(2) - spent, 0].max

  def state
    if share.nil? then :unknown
    elsif share < LOST_BELOW then :lost
    elsif share < WHOLE_FROM then :cut
    else :whole
    end
  end

  # What would be left of the grant if the year ended now.
  def kept
    return if granted.nil? || share.nil?

    case state
    when :lost then 0
    when :cut then (granted * share).round(2)
    else granted
    end
  end
end
