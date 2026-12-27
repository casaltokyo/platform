class Gestio::Texts::BlocksController < Gestio::BaseController
  include RecordWithTexts

  def new
    @block = Block.of_kind(params.expect(:kind)).new(id: Block.new_id, edition: Edition.new(owner: @record, language:))
    render formats: :turbo_stream
  end
end
