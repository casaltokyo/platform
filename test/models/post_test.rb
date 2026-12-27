require "test_helper"

class PostTest < ActiveSupport::TestCase
  setup do
    # The date of a post has no seconds.
    travel_to Time.current.beginning_of_minute
    @post = posts(:calcotada)
    EdgePurge.delete_all
  end

  test "a post without a date gets that of its first text, and keeps it" do
    post = Post.create!
    post.save_draft("ca", seen: nil, by: nil, title: "a", blocks: []).publish(by: nil)
    assert_equal Time.current, post.reload.published_at

    travel 1.day
    post.save_draft("ja", seen: nil, by: nil, title: "b", blocks: []).publish(by: nil)
    assert_equal 1.day.ago, post.reload.published_at
  end

  test "a post that is moved to a later date disappears now and comes back by itself" do
    @post.update! published_at: 2.days.from_now

    assert_not @post.visible?
    assert_equal({"change" => Time.current, "clock" => 2.days.from_now}, purges(@post))
    travel 2.days
    assert @post.visible?
  end

  test "a post that is moved to an earlier date appears then" do
    posts(:later).update! published_at: 1.hour.from_now

    assert_equal 1.hour.from_now, purges(posts(:later))["clock"]
    travel 1.hour
    assert posts(:later).visible?
  end

  test "a post that is hidden or shown again purges its page and the lists" do
    [Time.current, nil].each do |hidden_at|
      EdgePurge.delete_all
      @post.update!(hidden_at:)
      assert_equal @post.purge_tags.sort, EdgePurge.change.pluck(:tag).sort
      assert_equal hidden_at.nil?, @post.visible?
    end
  end

  test "the date of a post that visitors see cannot be empty" do
    assert_not @post.update(published_at: nil)
  end

  private

  def purges(post)
    EdgePurge.all.group_by(&:reason).transform_values do |rows|
      assert_equal post.purge_tags.sort, rows.map(&:tag).sort
      rows.map(&:due_at).uniq.sole
    end
  end
end
