require "test_helper"

class Payment::RefusalTest < ActiveSupport::TestCase
  test "each reason has its words in both languages, and no words are left without a code" do
    %i[ca ja].each do |language|
      texts = I18n.t("open.payments.refusals", locale: language)
      assert_equal [*Payment::Refusal::REASONS.keys, Payment::Refusal::GENERAL].sort, texts.keys.map(&:to_s).sort
    end
  end

  test "each code has one reason, and a card that was reported gets the general one" do
    assert_equal Payment::Refusal::REASONS.values.flatten.tally, Payment::Refusal::CODES.transform_values { 1 }
    %w[lost_card stolen_card fraudulent merchant_blacklist pickup_card].each { assert_not Payment::Refusal::CODES.key?(it) }
  end
end
