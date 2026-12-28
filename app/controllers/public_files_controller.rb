class PublicFilesController < ApplicationController
  include EdgeCached
  include SendsFiles

  # Not longer in a browser, which no purge reaches: a photo that somebody wants gone has to go.
  self.browsers_keep_for = 1.day
  self.edge_keeps_for = 30.days
  self.tag_of_all = EdgeTags::FILES

  def show
    blob = ActiveStorage::Blob.find_by(key: params[:key], service_name: StoredFile::PUBLIC)
    return lead_to_present_file unless blob
    not_found unless complete?(blob)

    EdgeTags.show StoredFile.edge_tag_of(blob.key)
    # Rails makes a download of what could run in the browser.
    forced = blob.forced_disposition_for_serving
    disposition = forced ? ActionDispatch::Http::ContentDisposition.format(disposition: forced, filename: blob.filename.sanitized) : "inline"
    send_from_disk blob, content_type: blob.content_type_for_serving, disposition:
  end

  private

  # Mails that were sent and links that people shared, which have the picture for social networks, go on showing a
  # photo whose files were made again. Anybody can ask for any address, so the others are not looked for.
  def lead_to_present_file
    version = (Photo::WebVersion.with_former_key(params[:key]) if params[:key].end_with?(".jpg")) or not_found
    redirect_to version.address, status: :found
  end

  # One that is still being written would be stored as it is at that moment.
  def complete?(blob)
    path = blob.service.path_for(blob.key)
    File.exist?(path) && File.size(path) == blob.byte_size
  end

  # While the site is off EdgePurge asks for nothing, so nothing may be stored. A part that is loaded, as
  # Part.on? does, would add the tag of all the pages.
  def storable? = super && Part.switched_on.exists?(name: "public_site")
end
