module ApplicationHelper
  # For a link to a part, which would lead nowhere while the part is off.
  # Asked once for a page, which can have a link in every row of a list.
  def part_on?(name) = (@_parts_on ||= Hash.new { |parts, part| parts[part] = Part.on?(part) })[name]
end
