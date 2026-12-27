class Block::File < Block
  FIELDS = %i[site_file_id label]

  self.worded = %i[label]

  setting :site_file_id, :label

  def nothing_to_show? = site_file.nil?
end
