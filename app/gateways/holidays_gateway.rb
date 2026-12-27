# The government of Japan, which publishes the public holidays of this year and the next one as a file.
class HolidaysGateway < ApplicationGateway
  # In the encoding of Windows. Holiday.tidy reads it.
  def published = exchange(Net::HTTP::Get.new(URI(Holiday::SOURCE))).body
end
