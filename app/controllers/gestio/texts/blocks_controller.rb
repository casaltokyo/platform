class Gestio::Texts::BlocksController < Gestio::BaseController
  include RecordWithTexts

  def new
    @block = Block.of_kind(params.expect(:kind)).new(id: Block.new_id)
    render formats: :turbo_stream
  end
end
