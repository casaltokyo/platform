# Stand-ins for the outside services, in development and tests. Each inherits the rules of the real
# class and replaces only what talks to the service.
module Fake
  def self.reset = Recorder.fakes.each(&:reset)
end
