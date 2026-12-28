class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # What the form of a record shows, so that nobody saves over what somebody else has changed since.
  def self.has_settings(*names)
    include HasSettings

    self.settings = names
  end

  # What begins with something invented is invented too, and is deleted with it before the site opens. Only then: a real
  # record that is joined to something invented later stays.
  def self.invented_with(*owners)
    before_validation -> { self.test_data ||= owners.any? { |owner| public_send(owner).try(:test_data) } }, on: :create
  end
end
