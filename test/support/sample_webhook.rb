# Stands for the class that works on the messages of a service. It writes a row, as the real ones do.
class SampleWebhook
  # A table that nothing else in these tests writes in.
  class Result < ApplicationRecord
    self.table_name = "holiday_lists"
  end

  cattr_accessor :failure

  def self.process(event)
    Result.create! content: event.data.fetch("text")
    raise failure if failure
  end
end
