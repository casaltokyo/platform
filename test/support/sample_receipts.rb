require "support/sample_photos"

# A record with a file and with texts, as the parts that ask the assistant will have.
module SampleReceipts
  include SamplePhotos

  class Receipt < ApplicationRecord
    self.table_name = "sample_receipts"

    include HasProposals

    has_one_attached :receipt

    def given_for(purpose)
      case purpose
      when :receipt_reading then {receipt:}
      when :translation then {into: "ja", texts: {title:, body:}}
      end
    end
  end

  private

  def create_receipts
    ActiveRecord::Base.connection.create_table(:sample_receipts, id: :string) do |t|
      t.string :title
      t.string :body
      t.boolean :test_data, null: false, default: false
      t.timestamps
    end
    Receipt.reset_column_information
  end

  def new_receipt(file: AssistantTrial.picture.download, filename: "receipt.png", **)
    Receipt.create!(title: "Castells a la plaça", body: "<p>Vine!</p>", receipt: {io: StringIO.new(file), filename:}, **)
  end
end
