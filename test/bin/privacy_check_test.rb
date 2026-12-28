require "test_helper"
require "open3"

# Runs the real hooks in a throwaway repository. The bad samples are put together from pieces, so
# that this file passes the check it tests.
class PrivacyCheckTest < ActiveSupport::TestCase
  ADDRESS = ["anna", "casal.invalid"].join("@")
  MOBILE = "090-" + "1234-5678"
  NOT_CHECKED = "NOT the private names"

  setup do
    @repo = Dir.mktmpdir
    FileUtils.mkdir_p %w[bin config].map { File.join(@repo, it) }
    FileUtils.cp Rails.root.join("bin/privacy_check"), File.join(@repo, "bin")
    FileUtils.cp Rails.root.join("config/privacy_allowlist.yml"), File.join(@repo, "config")
    FileUtils.cp_r Rails.root.join(".githooks"), @repo
    File.write File.join(@repo, "bin/herb"), "#!/bin/sh\n! grep -r 'a bad template' \"$2\" 2>/dev/null\n", perm: 0o755
    @names = File.join(@repo, ".git/names.txt")
    git! "init", "--initial-branch=topic"
    git! "config", "core.hooksPath", ".githooks"
    # git tidies up in a process that goes on afterwards, and would write in a folder that is being removed.
    git! "config", "maintenance.auto", "false"
    git! "config", "casal.privateNames", @names
    File.write @names, "\u{FEFF}Quuxley\n# Invented\nZorblax\nBlue Heron\nNúria Zorb\n架空\nカザリー\n"
    git! "add", "."
    git! "commit", "--message=Start"
  end

  teardown { FileUtils.remove_entry @repo }

  test "an address outside the allow list is refused with its file and line, and without printing it" do
    result = commit "test/people.yml" => "one\ntwo: #{ADDRESS}\n"
    assert_refused result, "test/people.yml:2: an email address"
    assert_not_includes result.output, ADDRESS
  end

  test "invented people pass" do
    assert_passes commit("a.txt" => "anna@example.com, pere@mail.example.com, 090-0000-0000, info@casal.tokyo, 連絡先はanna@example.comまで, flowbite@2.5.10")
  end

  test "phone numbers are refused" do
    [
      MOBILE, MOBILE.delete("-"), "電話#{MOBILE}まで", MOBILE.tr("0-9-", "０-９－"), "03-" + "1234-5678", "(03" + ") 1234-5678",
      "+81" + "-90-1234-5678", "+34 612" + " 345 678", "612 34" + " 56 78", "612" + "345678"
    ].each { assert_refused check_text("Call #{it}."), "a phone number" }
  end

  test "other numbers pass" do
    assert_passes check_text(<<~TEXT)
      2026-12-27 11:46:56 +0900, 0123456789, ¥911,200, 14.03.2027, 20261227030405
      <path d="M612 345 678z" />
      00000000-0000-7123-8456-012345678901, wght@600 700 800, sha256=0901234567890123, Rails 8.1.4.1
    TEXT
  end

  test "secrets are refused" do
    {
      "-----BEGIN OPENSSH " + "PRIVATE KEY-----" => "a private key",
      "sk_" + "live_#{"a1" * 12}" => "a Stripe key",
      "RAILS_MASTER_KEY=" + "0123456789abcdef" * 2 => "a key of the application",
      "ENV[\"RAILS_MASTER_KEY\"] = \"" + "0123456789abcdef" * 2 => "a key of the application",
      "\"SECRET_KEY_BASE\" => \"" + "0123456789abcdef" * 2 => "a key of the application",
      "鍵AKIA" + "ABCDEFGHIJKLMNOP" => "an AWS key",
      "AIza" + "a1" * 17 + "b" => "a Google key",
      "ghp_" + "a1" * 18 => "a GitHub token",
      "github_pat_" + "a1" * 25 => "a GitHub token",
      "whsec_" + "a1" * 12 => "a webhook secret",
      "sk-" + "a1" * 10 => "an API key",
      "xoxb-" + "a1" * 5 => "a Slack token",
      "https://user:" + "word@example.com" => "a password in an address",
      "redis://:" + "word@example.com" => "a password in an address",
      "/home/" + "anna/notes" => "a path on somebody's machine"
    }.each { |text, reason| assert_refused commit("a.txt" => text), "a.txt:1: #{reason}" }
  end

  test "files that never belong are refused by their path" do
    [".claude/settings.json", ".env", ".env.production", "config/id_ed25519", "config/known_hosts", "config/master.key", "docs/server.PEM", "docs/copy.SQLITE3", "storage/production.sqlite3", "docs/census.xlsx", "docs/minutes.pdf"].each do |path|
      assert_refused commit(path => "x"), path
    end
  end

  test "a file on the allow list passes" do
    allowlist = File.join(@repo, "config/privacy_allowlist.yml")
    File.write allowlist, File.read(allowlist).sub("paths: []", "paths: [docs/formulació.xlsx]")
    assert_passes commit("docs/formulació.xlsx" => "\0\x89".b)
  end

  test "a private name is refused without printing it" do
    ["the zorblax app", "ZORBLAX_HOST", "blue-heron", "blue\nheron", "代表の架空さん", "カザリーさん", "代表Zorblaxです", "Blue・Heron", "blue.heron", "Núria Zorb", "nuria-zorb", "Quuxley"].each do |text|
      result = commit "a.txt" => text
      assert_refused result, "a.txt:1: a name from the private list"
      assert_no_match(/zorb|heron|架空|カザリー|quux/i, result.output)
    end
    assert_passes commit("a.txt" => "zorblaxian")
  end

  test "an address or a number in a path is refused without printing it" do
    {ADDRESS => "an email address", MOBILE => "a phone number"}.each do |secret, reason|
      result = commit "docs/#{secret} x.txt" => "x"
      assert_refused result, "docs/[hidden] x.txt (its path):1: #{reason}"
      assert_not_includes result.output, secret
    end
  end

  test "a folder called home is not a path on a machine" do
    assert_passes commit("a.txt" => "app/views/home/show.html.erb")
  end

  test "an address with Japanese letters is refused" do
    ["架空会.invalid", "casal.invalidとwww.example.com"].each do |domain|
      assert_refused commit("a.txt" => ["anna", domain].join("@")), "a.txt:1: an email address"
    end
    assert_refused commit("a.txt" => ["架空", "casal.invalid"].join("@")), "a.txt:1: an email address"
  end

  test "the whole repository is checked from any folder" do
    commit! files: {"a.txt" => ADDRESS, "docs/b.txt" => "x"}
    result = run_in_repo "bash", "-c", "cd docs && ../bin/privacy_check"
    assert_refused result, "a.txt:1: an email address"
  end

  test "a branch with an accent is pushed whatever the language of the machine" do
    remote
    git! "branch", "pàgina"
    assert_passes git("push", "origin", "pàgina", env: {"LC_ALL" => "C"})
  end

  test "somebody's folder in a path is hidden" do
    result = commit "docs/-/home/" + "invented/x.txt" => "x"
    assert_refused result, "docs/-[hidden]/x.txt (its path):1: a path on somebody's machine"
  end

  test "a private name in a path is hidden" do
    result = commit "docs/zorblax.md" => "x"
    assert_refused result, "docs/[hidden].md (its path):1: a name from the private list"
    assert_not_includes result.output, "zorblax"
  end

  test "a git that fails is not taken for an empty repository" do
    FileUtils.rm_rf File.join(@repo, ".git/objects")
    assert_not run_in_repo("bin/privacy_check").success
  end

  test "what is staged is checked and not the working tree" do
    write "a.txt" => ADDRESS
    git! "add", "--all"
    write "a.txt" => "clean"
    assert_refused git("commit", "--message=Add"), "a.txt:1"
  end

  test "a spreadsheet export in utf 16 is read" do
    assert_refused commit("a.csv" => "\uFEFFname,#{ADDRESS}".encode("UTF-16LE").b), "a.csv:1: an email address"
  end

  test "a picture is searched for names and not for addresses" do
    assert_passes commit("a.png" => "\0\x89#{ADDRESS}".b)
    assert_refused commit("a.png" => "\0\x89 Zorblax ".b), "a.png:1: a name from the private list"
    assert_refused commit("text.png" => ADDRESS), "text.png:1: an email address"
  end

  test "an empty folder of the application can be kept" do
    assert_passes commit("log/.keep" => "", "tmp/pids/.keep" => "")
    assert_refused commit("log/production.log" => "x"), "log/production.log"
  end

  test "a file that cannot be read is refused" do
    ["Zorblax 架空".encode("CP932").b, "Zorblax".encode("UTF-16LE").b].each do |content|
      assert_refused commit("a.csv" => content), "a.csv: it cannot be read"
    end
  end

  test "every tracked file is checked" do
    commit! files: {"a.txt" => ADDRESS}
    assert_refused run_in_repo("bin/privacy_check"), "a.txt:1"
  end

  test "without the list it says that names were not checked" do
    git! "config", "--unset", "casal.privateNames"
    [run_in_repo("bin/privacy_check"), commit("a.txt" => "zorblax")].each do |result|
      assert_passes result
      assert_includes result.output, NOT_CHECKED
      assert_not_includes result.output, "nothing to refuse"
    end
  end

  test "a list that is configured and missing or empty is an error" do
    File.write @names, "# nothing\n"
    assert_not run_in_repo("bin/privacy_check").success
    File.delete @names
    assert_not run_in_repo("bin/privacy_check").success
  end

  test "the environment variable names the list" do
    git! "config", "--unset", "casal.privateNames"
    result = run_in_repo "bin/privacy_check", "--text", env: {"CASAL_PRIVATE_NAMES" => @names}, stdin_data: "For Zorblax"
    assert_refused result, "a name from the private list"
  end

  test "a commit message is checked" do
    write "a.txt" => "x"
    git! "add", "--all"
    assert_refused git("commit", "--message=Call #{MOBILE}"), "commit message:1: a phone number"
    assert_passes git("commit", "--message=Add a file")
  end

  test "a message with accents is read whatever the language of the machine" do
    write "a.txt" => "x"
    git! "add", "--all"
    assert_passes git("commit", "--message=Afegeix la pàgina", env: {"LC_ALL" => "C"})
  end

  test "what git adds to a message in the editor is not part of it" do
    commit! files: {"a.txt" => ADDRESS}
    write "a.txt" => "clean"
    git! "add", "--all"
    author = "--author=Anna <#{ADDRESS}>"
    assert_passes git("commit", "--verbose", "--edit", author, "--message=Clean", env: {"GIT_EDITOR" => "true"})
  end

  test "a pull request text is checked" do
    assert_refused check_text("Title\n\nLike in Zorblax"), "text:3: a name from the private list"
    assert_passes check_text("Title\n\nA text")
  end

  test "a push checks the messages that leave" do
    remote
    git! "push", "origin", "topic"
    commit! message: "Ask #{ADDRESS}"
    commit! message: "Clean"
    assert_refused git("push", "origin", "topic"), "an email address"
    assert_passes git("push", "--no-verify", "origin", "topic")
    commit! message: "Next"
    assert_passes git("push", "origin", "topic")
  end

  test "a push checks what a later commit removes" do
    remote
    commit! files: {"docs/a.txt" => ADDRESS}
    git! "rm", "docs/a.txt"
    commit! message: "Remove"
    assert_refused git("push", "origin", "topic"), "docs/a.txt:1: an email address"
  end

  test "the commits of a range are checked, also once they are on the remote" do
    remote
    commit! files: {"docs/a.txt" => ADDRESS}, message: "For Zorblax"
    git! "rm", "docs/a.txt"
    commit! message: "Remove"
    git! "push", "--no-verify", "origin", "topic"

    result = run_in_repo "bin/privacy_check", "--commits", "HEAD~2..HEAD"
    assert_refused result, "docs/a.txt:1: an email address"
    assert_refused result, "1: a name from the private list"
    assert_passes run_in_repo("bin/privacy_check", "--commits", "HEAD~1..HEAD")
  end

  test "a push checks what was added to a file and taken out later, also in the first commit" do
    remote
    git! "checkout", "--orphan", "new"
    commit! files: {"first.txt" => ADDRESS, "second.txt" => "x"}
    commit! files: {"first.txt" => "x", "second.txt" => MOBILE}
    commit! files: {"second.txt" => "x"}

    result = git("push", "origin", "new")
    assert_refused result, "first.txt:1: an email address"
    assert_refused result, "second.txt:1: a phone number"
  end

  test "a push checks what was written while merging" do
    remote
    git! "checkout", "--quiet", "-b", "other"
    commit! files: {"b.txt" => "x"}
    git! "checkout", "--quiet", "topic"
    commit! files: {"c.txt" => "x"}
    git! "merge", "--quiet", "--no-commit", "other"
    commit! files: {"b.txt" => ADDRESS}, message: "Merge"
    assert_refused git("push", "origin", "topic"), "b.txt:1: an email address"
  end

  test "a push checks the name of the branch and the text of a tag" do
    remote
    assert_refused git("push", "origin", "topic:zorblax"), "a name from the private list"
    git! "tag", "--annotate", "v1", "--message=For Zorblax"
    assert_refused git("push", "origin", "v1"), "tag refs/tags/v1"
  end

  test "a push with a template that is refused does not leave, and says which" do
    remote
    assert_passes commit("app/views/a.erb" => "a bad template\n")
    assert_refused git("push", "origin", "topic"), "app/views/a.erb"
    assert_passes commit("app/views/a.erb" => "a good one\n")
    assert_passes git("push", "origin", "topic")
  end

  test "a push to main is refused, whether it creates, changes or deletes it" do
    remote
    assert_refused git("push", "origin", "topic:main"), "only through a pull request"
    git! "push", "--no-verify", "origin", "topic:main"
    commit! message: "Next"
    assert_refused git("push", "origin", "topic:main"), "only through a pull request"
    assert_refused git("push", "origin", ":main"), "only through a pull request"
    assert_passes git("push", "origin", "topic")
  end

  private

  Result = Data.define(:output, :success)

  def assert_refused(result, reason)
    assert_not result.success, "accepted, and should be refused for: #{reason}"
    assert_includes result.output, reason
  end

  def assert_passes(result) = assert(result.success, result.output)

  def check_text(text) = run_in_repo("bin/privacy_check", "--text", stdin_data: text)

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
    git! "config", "--file", ".git/remote.git/config", "receive.autogc", "false"
    git! "remote", "add", "origin", File.join(@repo, ".git/remote.git")
  end

  def write(files)
    files.each do |path, content|
      full = File.join(@repo, path)
      FileUtils.mkdir_p File.dirname(full)
      File.binwrite full, content
    end
  end

  def git(...) = run_in_repo("git", "-c", "user.name=Anna", "-c", "user.email=anna@example.com", ...)
  def git!(...) = git(...).tap { assert_passes it }

  def run_in_repo(*command, env: {}, **)
    env = {"CASAL_PRIVATE_NAMES" => nil, "GIT_CONFIG_GLOBAL" => File::NULL, "GITHUB_ACTIONS" => nil}.merge(env)
    output, status = Open3.capture2e(env, *command, chdir: @repo, **)
    Result.new output:, success: status.success?
  end
end
