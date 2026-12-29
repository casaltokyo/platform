# A photo in its whole size as a JPEG, without what the camera wrote in it but the colour profile.
module Photo::Copy
  def self.of(path)
    Photo::Memory.free_after do
      picture = Vips::Image.new_from_file(path, fail_on: :truncated).autorot
      picture = picture.flatten(background: 255) if picture.has_alpha?
      picture.jpegsave_buffer(Q: 92, keep: :icc)
    end
  end
end
