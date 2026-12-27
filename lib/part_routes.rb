# In a routes file, part(:newsletter) { ... } holds the addresses that exist only while the part is on.
# The workspace and the hooks stay outside: the board prepares a part before it is on, and a payment
# can still arrive after it is off.
module PartRoutes
  def part(name, &)
    raise KeyError, "There is no part called #{name}" unless Part::KEYS.key? name
    constraints(->(_request) { Part.on? name }, &)
  end
end
