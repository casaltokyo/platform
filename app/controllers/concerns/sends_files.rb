# Sends a file from the disk. On the server the answer only names the file, and Thruster reads and sends
# it: a thread of Ruby would otherwise be busy until the last byte.
module SendsFiles
  extend ActiveSupport::Concern

  include ActiveStorage::FileServer

  private

  def send_from_disk(blob, content_type:, disposition:)
    # Thruster takes the asked part out of the whole file. Rack would read that part itself.
    request.delete_header "HTTP_RANGE" if Rails.configuration.action_dispatch.x_sendfile_header
    serve_file blob.service.path_for(blob.key), content_type:, disposition:
  end
end
