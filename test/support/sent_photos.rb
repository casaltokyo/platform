require "support/sample_photos"

# Photos that somebody sent with the link of an activity.
module SentPhotos
  include SamplePhotos

  private

  def sender(name = "Pau Inventat", activity: @walk) = activity.open_photo_link(by: members(:anna)).photo_senders.create!(name:)

  def send_photo(path = draw(60, 40), from: sender, **) = PhotoUpload.receive(upload(path, **), from:)

  def publish_another_policy
    policy = LegalText.of("privacy")
    policy.save_draft "ca", seen: policy.newest_edition("ca").mark, by: members(:anna), title: "Privacitat", blocks: [{kind: "text", body: "<p>Nova</p>"}]
    policy.draft_edition("ca").publish by: members(:anna)
  end

  def drive_calls = Fake::GoogleDriveGateway.sent.pluck(:call)
  def in_drive = Fake::GoogleDriveGateway.files.map { it[:entry].name }
end
