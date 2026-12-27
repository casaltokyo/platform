# The activities to choose from, for the date and the words that are on the screen. They come in the body of
# the request, because an address is written in the log.
class Gestio::Expenses::SuggestionsController < Gestio::BaseController
  include OneExpense

  def create
    @expense.assign_attributes params.expect(expense: %i[description issued_on])
    render formats: :turbo_stream
  end
end
