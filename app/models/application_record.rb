class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # What the form of a record shows, so that nobody saves over what somebody else has changed since.
  def self.has_settings(*names)
    include HasSettings

    self.settings = names
  end
end
