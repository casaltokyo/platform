# Whoever publishes a text looks here first for those who do not want to appear in its photos and videos.
class Gestio::Texts::PhotoChecksController < Gestio::BaseController
  include RecordWithTexts

  before_action -> {
    @edition = params[:edition_id] ? @record.published_editions(language).find(params[:edition_id]) : @record.newest_edition(language)
    not_found unless @edition
  }

  def show
    @checks = @edition.missing_photo_checks(again: @edition.live?)
  end

  # looked_at are those that were on the page. The text can have others by now.
  def create
    looked_at = Array(params[:looked_at])
    PhotoCheck.pass @record.activity_photographed, @edition.photographed.select { PhotoCheck.key_of(it).in? looked_at }.select { @record.activity_photographed || it.activity }, Array(params[:people]), by: Current.member
    redirect_to editor_path, status: :see_other, notice: helpers.text_words(@edition.live? ? "photo_checks.create.done_live" : "photo_checks.create.done")
  end
end
