# Each start of the server prepares the database, so a new one and an old one both get them.
Rake::Task["db:prepare"].enhance do
  FirstContent.create
  LegalText.write_missing
end
