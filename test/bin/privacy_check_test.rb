require "minitest/autorun"
require "fileutils"
require "open3"
require "tmpdir"

# Runs the real hooks in a throwaway repository. The bad samples are put together from pieces, so
# that this file passes the check it tests.
class PrivacyCheckTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  ADDRESS = ["anna", "casal.invalid"].join("@")
  MOBILE = "090-" + "1234-5678"
  NOT_CHECKED = "NOT the private names"

  def setup
    @repo = Dir.mktmpdir
    FileUtils.mkdir_p %w[bin config].map { File.join(@repo, it) }
    FileUtils.cp File.join(ROOT, "bin/privacy_check"), File.join(@repo, "bin")
    FileUtils.cp File.join(ROOT, "config/privacy_allowlist.yml"), File.join(@repo, "config")
    FileUtils.cp_r File.join(ROOT, ".githooks"), @repo
    @names = File.join(@repo, ".git/names.txt")
    git! "init", "--initial-branch=topic"
    git! "config", "core.hooksPath", ".githooks"
    git! "config", "casal.privateNames", @names
    File.write @names, "# Invented\nZorblax\nBlue Heron\n架空\n"
    git! "add", "."
    git! "commit", "--message=Start"
  end

  def teardown = FileUtils.remove_entry(@repo)

  def test_an_address_outside_the_allow_list_is_refused_with_its_file_and_line
    assert_refused commit("test/people.yml" => "one\ntwo: #{ADDRESS}\n"), "test/people.yml:2: an email address"
  end

  def test_the_refusal_does_not_print_what_it_found
    refute_includes commit("a.txt" => ADDRESS).output, ADDRESS
  end

  def test_invented_people_pass
    assert_passes commit("a.txt" => "anna@example.com, pere@mail.example.com, 090-0000-0000, info@casal.tokyo")
  end

  def test_phone_numbers_are_refused
    [
      MOBILE, MOBILE.delete("-"), MOBILE.tr("0-9-", "０-９－"), "03-" + "1234-5678", "(03" + ") 1234-5678",
      "+81" + "-90-1234-5678", "+34 612" + " 345 678", "612 34" + " 56 78", "612" + "345678"
    ].each { assert_refused check_text("Call #{it}."), "a phone number" }
  end

  def test_other_numbers_pass
    assert_passes check_text(<<~TEXT)
      2026-12-27 11:46:56 +0900, 0123456789, ¥911,200, 14.03.2027, 20261227030405
      00000000-0000-7123-8456-012345678901, wght@600 700 800, sha256=0901234567890123, Rails 8.1.4.1
    TEXT
  end

  def test_secrets_are_refused
    {
      "-----BEGIN OPENSSH " + "PRIVATE KEY-----" => "a private key",
      "sk_" + "live_#{"a1" * 12}" => "a Stripe key",
      "https://user:" + "word@example.com" => "a password in an address",
      "redis://:" + "word@example.com" => "a password in an address",
      "/home/" + "anna/notes" => "a path on somebody's machine"
    }.each { |text, reason| assert_refused commit("a.txt" => text), "a.txt:1: #{reason}" }
  end

  def test_files_that_never_belong_are_refused_by_their_path
    [".env", ".env.production", "config/master.key", "storage/production.sqlite3", "docs/census.xlsx", "docs/minutes.pdf"].each do |path|
      assert_refused commit(path => "x"), path
    end
  end

  def test_a_file_on_the_allow_list_passes
    allowlist = File.join(@repo, "config/privacy_allowlist.yml")
    File.write allowlist, File.read(allowlist).sub("paths: []", "paths: [docs/form.xlsx]")
    assert_passes commit("docs/form.xlsx" => "\0\x89".b)
  end

  def test_a_private_name_is_refused_without_printing_it
    ["the zorblax app", "ZORBLAX_HOST", "blue-heron", "blue\nheron", "代表の架空さん"].each do |text|
      result = commit "a.txt" => text
      assert_refused result, "a.txt:1: a name from the private list"
      refute_match(/zorblax|heron|架空/i, result.output)
    end
    assert_passes commit("a.txt" => "zorblaxian")
  end

  def test_an_address_in_a_path_is_refused
    assert_refused commit("docs/#{ADDRESS}.txt" => "x"), "(its path):1: an email address"
  end

  def test_a_folder_called_home_is_not_a_path_on_a_machine
    assert_passes commit("a.txt" => "app/views/home/show.html.erb")
  end

  def test_a_private_name_in_a_path_is_hidden
    result = commit "docs/zorblax.md" => "x"
    assert_refused result, "docs/[hidden].md (its path):1: a name from the private list"
    refute_includes result.output, "zorblax"
  end

  def test_a_git_that_fails_is_not_taken_for_an_empty_repository
    FileUtils.rm_rf File.join(@repo, ".git/objects")
    refute run!("bin/privacy_check").success
  end

  def test_what_is_staged_is_checked_and_not_the_working_tree
    write "a.txt" => ADDRESS
    git! "add", "--all"
    write "a.txt" => "clean"
    assert_refused git("commit", "--message=Add"), "a.txt:1"
  end

  def test_a_spreadsheet_export_in_utf_16_is_read
    assert_refused commit("a.csv" => "\uFEFFname,#{ADDRESS}".encode("UTF-16LE").b), "a.csv:1: an email address"
  end

  def test_a_picture_is_searched_for_names_and_not_for_addresses
    assert_passes commit("a.png" => "\0\x89#{ADDRESS}".b)
    assert_refused commit("a.png" => "\0\x89 Zorblax ".b), "a.png:1: a name from the private list"
    assert_refused commit("text.png" => ADDRESS), "text.png:1: an email address"
  end

  def test_an_empty_folder_of_the_application_can_be_kept
    assert_passes commit("log/.keep" => "", "tmp/pids/.keep" => "")
    assert_refused commit("log/production.log" => "x"), "log/production.log"
  end

  def test_a_file_that_cannot_be_read_is_refused
    ["Zorblax 架空".encode("CP932").b, "Zorblax".encode("UTF-16LE").b].each do |content|
      assert_refused commit("a.csv" => content), "a.csv: it cannot be read"
    end
  end

  def test_every_tracked_file_is_checked
    commit! files: {"a.txt" => ADDRESS}
    assert_refused run!("bin/privacy_check"), "a.txt:1"
  end

  def test_without_the_list_it_says_that_names_were_not_checked
    git! "config", "--unset", "casal.privateNames"
    [run!("bin/privacy_check"), commit("a.txt" => "zorblax")].each do |result|
      assert_passes result
      assert_includes result.output, NOT_CHECKED
      refute_includes result.output, "nothing to refuse"
    end
  end

  def test_a_list_that_is_configured_and_missing_or_empty_is_an_error
    File.write @names, "# nothing\n"
    refute run!("bin/privacy_check").success
    File.delete @names
    refute run!("bin/privacy_check").success
  end

  def test_the_environment_variable_names_the_list
    git! "config", "--unset", "casal.privateNames"
    refute_includes run!("bin/privacy_check", env: {"CASAL_PRIVATE_NAMES" => @names}).output, NOT_CHECKED
  end

  def test_a_commit_message_is_checked
    write "a.txt" => "x"
    git! "add", "--all"
    assert_refused git("commit", "--message=Call #{MOBILE}"), "commit message:1: a phone number"
    assert_passes git("commit", "--message=Add a file")
  end

  def test_what_git_adds_to_a_message_in_the_editor_is_not_part_of_it
    commit! files: {"a.txt" => ADDRESS}
    write "a.txt" => "clean"
    git! "add", "--all"
    author = "--author=Anna <#{ADDRESS}>"
    assert_passes git("commit", "--verbose", "--edit", author, "--message=Clean", env: {"GIT_EDITOR" => "true"})
  end

  def test_a_pull_request_text_is_checked
    assert_refused check_text("Title\n\nLike in Zorblax"), "text:3: a name from the private list"
    assert_passes check_text("Title\n\nA text")
  end

  def test_a_push_checks_the_messages_that_leave
    remote
    git! "push", "origin", "topic"
    commit! message: "Ask #{ADDRESS}"
    commit! message: "Clean"
    assert_refused git("push", "origin", "topic"), "an email address"
    assert_passes git("push", "--no-verify", "origin", "topic")
    commit! message: "Next"
    assert_passes git("push", "origin", "topic")
  end

  def test_a_push_checks_what_a_later_commit_removes
    remote
    commit! files: {"docs/a.txt" => ADDRESS}
    git! "rm", "docs/a.txt"
    commit! message: "Remove"
    assert_refused git("push", "origin", "topic"), "docs/a.txt:1: an email address"
  end

  def test_a_push_checks_the_name_of_the_branch_and_the_text_of_a_tag
    remote
    assert_refused git("push", "origin", "topic:zorblax"), "a name from the private list"
    git! "tag", "--annotate", "v1", "--message=For Zorblax"
    assert_refused git("push", "origin", "v1"), "tag refs/tags/v1"
  end

  def test_only_the_first_push_of_main_is_accepted
    remote
    assert_passes git("push", "origin", "topic:main")
    commit! message: "Next"
    assert_refused git("push", "origin", "topic:main"), "only through a pull request"
    assert_refused git("push", "origin", ":main"), "only through a pull request"
    assert_passes git("push", "origin", "topic")
  end

  private

  Result = Data.define(:output, :success)

  def assert_refused(result, reason)
    refute result.success, "accepted, and should be refused for: #{reason}"
    assert_includes result.output, reason
  end

  def assert_passes(result) = assert(result.success, result.output)

  def check_text(text) = run!("bin/privacy_check", "--text", stdin_data: text)

  def commit(files)
    write files
    git! "add", "--all", "--force"
    git("commit", "--message=Add").tap { git! "reset", "--quiet", "--hard", "HEAD" }
  end

  def commit!(files: {}, message: "Add")
    write files
    git! "add", "--all"
    git! "commit", "--no-verify", "--allow-empty", "--message=#{message}"
  end

  def remote
    git! "init", "--bare", ".git/remote.git"
    git! "remote", "add", "origin", File.join(@repo, ".git/remote.git")
  end

  def write(files)
    files.each do |path, content|
      full = File.join(@repo, path)
      FileUtils.mkdir_p File.dirname(full)
      File.binwrite full, content
    end
  end

  def git(...) = run!("git", "-c", "user.name=Anna", "-c", "user.email=anna@example.com", ...)
  def git!(...) = git(...).tap { assert_passes it }

  def run!(*command, env: {}, **)
    env = {"CASAL_PRIVATE_NAMES" => nil, "GIT_CONFIG_GLOBAL" => File::NULL, "GITHUB_ACTIONS" => nil}.merge(env)
    output, status = Open3.capture2e(env, *command, chdir: @repo, **)
    Result.new output:, success: status.success?
  end
end
