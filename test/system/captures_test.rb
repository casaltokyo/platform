require "application_system_test_case"

class CapturesTest < ApplicationSystemTestCase
  test "four pages of a site become pictures for a phone and for a computer, as long as the page" do
    visit root_path
    site = page.server_url

    Dir.mktmpdir do |folder|
      files = Launch::Captures.new(site, folder:, post: "/blog").take
      sizes = files.to_h { |file| [file.basename.to_s, Vips::Image.new_from_file(file.to_s).size] }

      assert_equal %w[home programme donations post].product([390, 1280]).map { |name, width| "#{name}-#{width}.png" }.sort, sizes.keys.sort
      sizes.each { |name, (width, height)| assert name.include?("-#{width}.") && height > 300, "#{name} #{width} #{height}" }
    end
  end

  test "no picture enters the repository" do
    assert_raises(Launch::Captures::InTheRepository) { Launch::Captures.new("example.com", folder: Rails.root.join("tmp/captures"), post: "/blog") }

    Dir.mktmpdir do |folder|
      File.symlink Rails.root.join("tmp"), "#{folder}/pictures"
      assert_raises(Launch::Captures::InTheRepository) { Launch::Captures.new("example.com", folder: "#{folder}/pictures/new", post: "/blog") }
    end
  end
end
