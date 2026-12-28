class Gestio::Texts::PublicationsController < Gestio::BaseController
  include RecordWithTexts
  include SavesTexts

  # Publishes what is on the screen, saved or not.
  def update
    # Its kind can change in the settings while this text is open.
    return refuse_text(@record.unpublishable_because, status: :unprocessable_content) unless @record.publishable?

    published = @record.transaction do
      @edition = save_text
      @edition.publish(by: Current.member)
    end

    if published
      redirect_to editor_path, status: :see_other, notice: helpers.text_words("publications.update.#{done}")
    elsif @edition.errors.of_kind?(:base, :people)
      redirect_to polymorphic_path([:gestio, @record, :text, :photo_check], text_language: language), status: :see_other
    else
      render "gestio/texts/saved", formats: :turbo_stream, status: :unprocessable_content
    end
  end

  def destroy
    return redirect_to(editor_path, status: :see_other, alert: @record.why_needed) unless @record.withdrawable?

    @record.withdraw(language, seen: params[:live])
    redirect_to editor_path, status: :see_other, notice: helpers.text_words("publications.destroy.withdrawn")
  rescue Edition::Conflict => conflict
    # The draft on the screen may still be saved.
    refuse_text "changed", status: :precondition_failed, edition: conflict.edition
  end

  private

  def done
    return "published_sentence" unless @record.has_page?

    @record.reload.visible? ? "published" : "published_unseen"
  end
end
