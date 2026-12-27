# The page asks here until the assistant has read the receipt.
class Gestio::Expenses::ReadingsController < Gestio::BaseController
  include OneExpense

  def show
    return head(:no_content) if helpers.reading_stage(@expense) == "working"

    render formats: :turbo_stream
  end
end
