require "test_helper"
require "support/sample_grant_year"

class GrantReport::PasteRowsTest < ActiveSupport::TestCase
  include SampleGrantYear

  setup { fill_in_year }

  test "the rows of a line have the columns of the official sheet, in its order and without a blank row" do
    first, last = rows.blocks.values_at("A-H", "P-Z").map { |text| text.split("\n").map { it.split("\t", -1) } }

    assert_equal [["DIRECTA", "SUBMINISTRAMENT", "R-1", "10/11/2026", "12/11/2026", "Botiga de prova", "T1234567890123", "Gots i plats de paper"]], first.first(1)
    assert_equal %w[R-1 R-2 R-3], first.map(&:third)
    assert_equal [8], first.map(&:size).uniq
    assert_equal [
      ["Castanyada de prova", "Tallers", "JPY", "b) Mitjana període", "160,5", "10000", "909", "10000", "10000", "", ""],
      ["Castanyada de prova", "tallers", "", "", "", "3333", "", "3333", "3333", "", ""],
      ["Castanyada de prova", "Sala", "", "", "", "25000", "", "20000", "15000", "", ""]
    ], last
  end

  test "the amounts respect the checks of the sheet" do
    update @hall, charged_to_activity: 25_000, charged_to_grant: 15_000, charged_to_other_grant: 10_000, other_grant: "Ajuntament de prova"
    amounts = rows.blocks["P-Z"].split("\n").map { it.split("\t", -1) }

    assert_equal ["25000", "", "25000", "15000", "10000", "Ajuntament de prova"], amounts.last.last(6)
    assert_equal 3, amounts.size
    amounts.each do |cells|
      total, _, activity, grant, other = cells[5..9].map(&:to_i)
      assert_operator activity, :<=, total
      assert_operator grant, :<=, activity
      assert_operator grant + other, :<=, total
    end
  end

  test "a text stays in its cell, in one piece" do
    update @paper, note: "Primera línia\nsegona\tamb\u200b tabulador", description: "Assegurança".unicode_normalize(:nfd)

    assert_equal 3, rows.blocks["P-Z"].lines.size
    assert_equal "Castanyada de prova: Primera línia segona amb tabulador", rows.blocks["P-Z"].split("\t").first
    assert_equal "Assegurança", rows.blocks["A-H"].lines.first.chomp.split("\t").last
  end

  test "what a sheet would change says that it is a text" do
    {"=1+1" => "'=1+1", "+81" => "'+81", "7-11" => "'7-11", "0012" => "'0012", "123456789012" => "'123456789012", "2026/11/10" => "'2026/11/10", "1E5" => "'1E5", "1E-5" => "'1E-5", "12E+3" => "'12E+3", "'a" => "''a", "\"=1+1\"" => "'\"=1+1\"", "\"Pa" => "'\"Pa", "＝1+1" => "'＝1+1", "＋81" => "'＋81",
     "(123)" => "'(123)", "12:30" => "'12:30", "Novembre 2026" => "'Novembre 2026", "10 nov." => "'10 nov.", "3 d'abril del 2027" => "'3 d'abril del 2027",
     "Marcadors 12" => "Marcadors 12", "Novembre" => "Novembre", "3 marcs" => "3 marcs", "70022331" => "70022331", "R-1" => "R-1", "A=1" => "A=1", "2026-000663" => "2026-000663"}.each do |number, cell|
      update @paper, number: number
      assert_equal cell, rows.blocks["A-H"].split("\t").third
    end
  end

  test "without a number of its own a receipt has that of its shop" do
    update @paper, number: nil
    assert_equal "S/N T1234567890123", rows.blocks["A-H"].split("\t").third
  end

  test "what a cell lacks is named, and the row is there" do
    assert_empty rows.lacking
    update @paper, official_type: nil, paid_on: nil, tax_id: nil, budget_line: nil
    @glue.update_columns note: "a" * 1_000

    assert_equal({@paper => %i[no_type no_paid_on no_tax_id no_concept], @glue => %i[note_cut]}, rows.lacking)
    assert_equal ["DIRECTA", "", "R-1", "10/11/2026", "", "Botiga de prova", "", "Gots i plats de paper"], rows.blocks["A-H"].lines.first.chomp.split("\t", -1)
    assert_equal 1_000, rows.blocks["P-Z"].lines.second.split("\t").first.length
  end

  test "a line without expenses has no rows" do
    Expense.where(grant_line: "L4").delete_all
    assert_equal({"A-H" => "", "P-Z" => ""}, report.line("L4").rows.blocks)
  end

  private

  def rows = report.line("L2").rows
  def update(expense, **fields) = expense.update_columns(fields)
end
