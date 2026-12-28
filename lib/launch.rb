# Whether the site can open. Launch::Check looks at what the platform has to do well by itself, at its live address.
# Launch::Waiting lists what only a person can do.
#
# Each answer is a line for somebody who does not write programs: what is wrong, and what to do.
module Launch
  # The site does not answer, so nothing was looked at.
  Unreachable = Class.new(StandardError)

  def self.megabytes(bytes) = format("%.1f MB", bytes / 1_000_000.0)

  # To run on the server, as docs/first_start.md says.
  def self.command(task) = "bin/rails \"#{task}\""
end
