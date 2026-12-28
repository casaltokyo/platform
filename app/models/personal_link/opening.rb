# That somebody opened a link that shows people, also when none of them is a saved child. Who read which saved child is
# an AccessRecord.
class PersonalLink::Opening < ApplicationRecord
  belongs_to :personal_link
end
