# A record about a person that has no place in a public page, which is stored for everybody. sensitive names
# what is encrypted in the database and is noted in Current.sensitive_reads when it is read: RecordedAccess
# writes down who read a child, and the assistant is not asked where any of it was read.
#
#   class Child < ApplicationRecord
#     include Sensitive
#     sensitive :name, :birth_date, :allergies
#   end
#
# pluck reads a column without the record, and nobody notes it: load the records instead. The names of the
# parameters go in config/initializers/filter_parameter_logging.rb.
module Sensitive
  extend ActiveSupport::Concern

  InPublicPage = Class.new(StandardError)

  included do
    # An error quotes a record as inspect writes it.
    self.attributes_for_inspect = [:id]

    after_find { raise InPublicPage, "A #{self.class.name} is not for a public page" if EdgeTags.shown }
  end

  class_methods do
    def sensitive(*names)
      encrypts(*names)
      names.each do |name|
        define_method(name) do
          Current.sensitive_reads << self if persisted?
          super()
        end
      end
    end
  end
end
