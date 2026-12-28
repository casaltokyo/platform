CI.run do
  step "Setup", "bin/setup --skip-server"

  # In GitHub a job of its own does it, on drafts too, and only that one has the private names.
  step "Privacy: personal data and secrets", "bin/privacy_check" unless ENV["GITHUB_ACTIONS"]

  step "Style: Ruby", "bin/standardrb --parallel"
  # Herb walks the folder it is given and does not read .gitignore.
  step "Style: templates", "bin/herb analyze app"

  step "Security: gems", "bin/bundler-audit check --update"
  step "Security: importmap", "bin/importmap audit"
  step "Security: code", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"

  if success?
    step "Tests: Rails", "bin/rails test"
    step "Tests: browser", "bin/rails test:system"
    step "Tests: seeds", "env RAILS_ENV=test bin/rails db:seed:replant"
    # The fixtures do not empty a table that has none, and what the seeds left in it would break the next test.
    step "Tests: empty database again", "bin/rails db:test:prepare"
  else
    failure "The tests did not run", "They take minutes. Correct what is above first."
  end
end
