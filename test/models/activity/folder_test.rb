require "test_helper"
require "support/sent_photos"

class Activity::FolderTest < ActiveSupport::TestCase
  include SentPhotos

  setup { @chestnuts = activities(:chestnuts) }

  test "the folder is named as the board does, by year, month and name" do
    @chestnuts.update_columns starts_at: Time.zone.local(2027, 3, 14, 11)
    {"Calçotada" => "2027.03 Calçotada", "Calçotada 2027" => "2027.03 Calçotada", "Calçotada, 2027 al parc" => "2027.03 Calçotada al parc", "2027" => "2027.03 2027", "Arròs/paella" => "2027.03 Arròs-paella"}.each do |title, expected|
      Edition.where(owner: @chestnuts).update_all title: title
      assert_equal expected, Activity::Folder.name_for(Activity.find(@chestnuts.id))
    end
  end

  test "each activity that is to come gets one folder, also when the job runs twice" do
    activities(:dinner).update_columns cancelled_at: Time.current
    2.times { every_minute }

    wanted = Activity.upcoming.not_cancelled.where(kind_name: %w[paid free session course])
    assert_predicate wanted, :any?
    assert_equal wanted.map { Activity::Folder.name_for it }.sort, in_drive.sort
    assert_equal ["activities"], Fake::GoogleDriveGateway.files.pluck(:folder).uniq
    assert_not Activity::Folder.exists?(activity: activities(:walk))
    assert_not Activity::Folder.exists?(activity: activities(:dinner))
  end

  test "a folder whose answer was lost is found by its mark, not made again" do
    folder = Activity::Folder.of(@chestnuts)
    made = GoogleDriveGateway.current(part: nil).create_folder(name: "Un altre nom", parent: "activities", mark: "folder-#{folder.id}")
    folder.carry_out
    assert_equal made.id, folder.reload.drive_id
    assert_equal 1, drive_calls.count(:create_folder)
  end

  test "another date gives the same folder another name, and one that a member named by hand stays" do
    every_minute
    folder = @chestnuts.drive_folder
    Fake::GoogleDriveGateway.new.rename folder.drive_id, "Castanyes, fotos bones"
    every_minute
    assert_includes in_drive, "Castanyes, fotos bones"

    @chestnuts.update_columns starts_at: @chestnuts.starts_at + 1.month, ends_at: @chestnuts.ends_at + 1.month
    every_minute
    assert_includes in_drive, "2126.12 #{Activity::Folder.name_for(@chestnuts.reload).split(" ", 2).last}"
    assert_equal folder.drive_id, folder.reload.drive_id
  end

  test "a folder that is gone from Drive is made again when it needs another name" do
    every_minute
    folder = @chestnuts.drive_folder
    before = folder.drive_id
    @chestnuts.update_columns starts_at: @chestnuts.starts_at + 1.month, ends_at: @chestnuts.ends_at + 1.month
    folder.start_again
    Fake::GoogleDriveGateway.files = []
    Activity::Folder.find(folder.id).carry_out
    assert_predicate folder.reload, :done?
    assert_not_equal before, folder.drive_id
    assert_includes in_drive, folder.name
  end

  test "a folder stays as it is while its activity has no name" do
    every_minute
    folder, name = @chestnuts.drive_folder, @chestnuts.drive_folder.name
    Edition.where(owner: @chestnuts).update_all title: nil
    assert_nil Activity::Folder.name_for(Activity.find(@chestnuts.id))
    Activity::Folder.carry_out_unfinished
    assert_equal ["done", name], folder.reload.then { [it.state, it.name] }
  end

  test "without the key nothing is asked and nothing fails, and with it the folders are made" do
    on_the_server(google_service_account: "{}") { every_minute }
    folder = Activity::Folder.of(@chestnuts)
    on_the_server(google_service_account: "{}") { folder.carry_out }
    assert_equal ["pending", 0], folder.reload.then { [it.state, it.attempts] }
    assert_empty Incident.all

    every_minute
    assert_predicate folder.reload, :done?
  end

  private

  def every_minute = perform_enqueued_jobs { Activity::Folder.carry_out_unfinished }
end
