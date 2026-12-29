# Ruby does not see how much memory a picture takes, and gives it back so late that forty photos in a row fill what
# the server has.
module Photo::Memory
  def self.free_after
    yield
  ensure
    GC.start
  end
end
