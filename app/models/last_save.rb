# Who saved the settings of a record the last time, and from which form. The mark says what they were then.
class LastSave < ApplicationRecord
  belongs_to :record, polymorphic: true
  belongs_to :saved_by, class_name: "Member"
end
