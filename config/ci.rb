# Run using bin/ci

CI.run do
  step "Setup", "bin/setup --skip-server"

  step "Privacy: personal data and secrets", "bin/privacy_check"

  step "Style: Ruby", "bin/standardrb"
  # Herb walks the folder it is given and does not read .gitignore.
  step "Style: templates", "bin/herb analyze app"

  step "Security: gems", "bin/bundler-audit check --update"
  step "Security: importmap", "bin/importmap audit"
  step "Security: code", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"

  step "Tests: Rails", "bin/rails test"
  step "Tests: browser", "bin/rails test:system"
  step "Tests: seeds", "env RAILS_ENV=test bin/rails db:seed:replant"
end
