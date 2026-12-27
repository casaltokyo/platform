# Something worth telling the board. kind says what happened, and subject is the record it is about.
class BoardNotice < ApplicationRecord
  belongs_to :subject, polymorphic: true
end
