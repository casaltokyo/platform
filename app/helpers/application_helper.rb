module ApplicationHelper
  # For a link to a part, which would lead nowhere while the part is off.
  def part_on?(name) = Part.on?(name)
end
