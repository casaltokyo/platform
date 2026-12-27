require "active_storage/service/disk_service"

module ActiveStorage
  # The disk of the server, with a copy of each file in R2. Rails' own mirror is of no use here: its
  # job copies only the files of the default store, and it does not try a deletion again.
  class Service::CopiedDiskService < Service::DiskService
    def initialize(address: nil, **)
      super(**)
      @address = address
    end

    # A file can be deleted while it is being written, so StoredFile looks at it again afterwards.
    def upload(key, ...)
      super
      ::StoredFile.look_at key, store: name
    end

    private

    # Without a host, so that a page shows its files from the host where it was opened. A mail has no
    # such host, and ApplicationMailer gives one.
    def public_url(key, **)
      path = "#{@address}/#{key}"
      url_options ? ActionDispatch::Http::URL.full_url_for(**url_options, path:) : path
    end
  end
end
