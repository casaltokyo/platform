module Importable
  extend ActiveSupport::Concern

  included do
    after_destroy -> { ImportedRecord.forget self }
  end
end
