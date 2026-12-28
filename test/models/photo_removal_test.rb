require "test_helper"
require "support/sample_photos"

class PhotoRemovalTest < ActiveSupport::TestCase
  include SamplePhotos

  setup { @anna = members(:anna) }

  test "the photo goes in every size from the disk, Cloudflare and R2, with every other that is the same picture" do
    path = draw(900, 600)
    photo, other, different = ready_photo(path), ready_photo(path, album: albums(:dibuixos)), ready_photo(draw(800, 600))
    held = new_photo(path, held_at: Time.current)
    keys = [photo, other].flat_map { [it.original.key, *keys_of(it)] }
    originals = [photo, other].map { it.original.key }
    EdgePurge.delete_all

    removal = nil
    perform_enqueued_jobs { removal = PhotoRemoval.carry_out(photo, by: @anna) }

    assert_equal [different], Photo.where(id: [photo, other, held, different]).to_a
    assert keys.none? { on_disk it }
    assert_empty keys & Fake::R2Gateway.files.keys
    public_keys = keys - originals
    assert_equal 8, public_keys.size
    assert_empty public_keys.map { StoredFile.edge_tag_of it } - EdgePurge.pluck(:tag)
    keys_of(different).each { assert on_disk(it) }
    assert_not removal.open?
    assert_equal [@anna, albums(:castanyada).name], [removal.removed_by, removal.album_name]
  end

  test "a photo that was posted leaves a task, and the request closes with it" do
    photo, draft = ready_photo, social_drafts(:chestnuts_x_ca)
    draft.social_post.update! photo_id: photo.id
    draft.mark_posted photo_id: photo.id, by: @anna

    removal = PhotoRemoval.carry_out(photo, by: @anna)
    assert removal.open?
    assert_equal [draft], removal.social_drafts.to_a

    Task.undone.find_by!(kind: SocialDraft::TAKEDOWN).finish by: @anna
    assert_not PhotoRemoval.find(removal.id).open?
  end
end
