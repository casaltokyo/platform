require "active_storage/service/disk_service"

module ActiveStorage
  # The disk of the public files. PublicFile keeps a copy of each one in R2. Rails' own mirror is of no
  # use here: its job copies only the files of the default store.
  class Service::PublicDiskService < Service::DiskService
    def initialize(address:, **)
      super(public: true, **)
      @address = address
    end

    # A file can be deleted while it is being written, so PublicFile looks at it again afterwards.
    def upload(key, ...)
      super
      ::PublicFile.look_at key
    end

    private

    def public_url(key, **) = "#{@address}/#{key}"
  end
end
