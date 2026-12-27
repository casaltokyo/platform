# The files of the public store, for visitors. An address has no language and is good on every host.
class PublicFilesController < ApplicationController
  include EdgeCached
  include SendsFiles

  # Not longer in a browser, which no purge reaches: a photo that somebody wants gone has to go.
  self.browsers_keep_for = 1.day
  self.edge_keeps_for = 30.days
  self.tag_of_all = EdgeTags::FILES

  def show
    blob = ActiveStorage::Blob.find_by(key: params[:key], service_name: StoredFile::PUBLIC)
    raise ActionController::RoutingError, "Not Found" unless blob && complete?(blob)

    EdgeTags.show StoredFile.edge_tag_of(blob.key)
    # Rails makes a download of what could run in the browser.
    blob.service_metadata => {content_type:, **others}
    disposition = others.key?(:disposition) ? ActionDispatch::Http::ContentDisposition.format(disposition: others[:disposition], filename: blob.filename.sanitized) : "inline"
    send_from_disk blob, content_type:, disposition:
  end

  private

  # One that is still being written would be stored as it is at that moment.
  def complete?(blob) = File.size?(blob.service.path_for(blob.key)) == blob.byte_size

  # While the site is off EdgePurge asks for nothing, so nothing may be stored. A part that is loaded, as
  # Part.on? does, would add the tag of all the pages.
  def storable? = super && Part.switched_on.exists?(name: "public_site")
end
