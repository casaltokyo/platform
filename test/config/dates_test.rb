require "test_helper"

class DatesTest < ActiveSupport::TestCase
  test "Catalan months are lower case, with d' before a vowel" do
    assert_equal ["10 de gen.", "3 d'abr.", "3 d'ag.", "3 d'oct."], [[1, 10], [4, 3], [8, 3], [10, 3]].map { |month, day| write Date.new(2027, month, day), :short }
    assert_equal "3 d'abril de 2027", write(Date.new(2027, 4, 3), :long)
    assert_equal "1 de juny de 2027", write(Date.new(2027, 6, 1), :long)
  end

  test "Catalan times have 24 hours" do
    evening = Time.zone.local(2027, 4, 3, 21, 5)

    assert_equal "3 d'abr., 21:05", write(evening, :short)
    assert_equal "3 d'abril de 2027, 21:05", write(evening, :long)
    assert_equal "dissabte, 3 d'abril de 2027, 21:05", write(evening, :default)
  end

  test "Japanese dates and times" do
    evening = Time.zone.local(2027, 4, 3, 21, 5)

    assert_equal ["4月3日 21:05", "2027年4月3日 21:05", "2027年4月3日(土) 21:05"], %i[short long default].map { write evening, it, :ja }
    assert_equal ["4月3日", "2027年4月3日(土)", "2027/04/03"], %i[short long default].map { write evening.to_date, it, :ja }
  end

  private

  def write(date, format, locale = :ca) = I18n.l(date, format:, locale:)
end
