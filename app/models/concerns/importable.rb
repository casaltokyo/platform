module Importable
  extend ActiveSupport::Concern

  included do
    has_many :imported_records, as: :record

    after_destroy -> { ImportedRecord.forget self }
  end
end
