Rake::Task["db:prepare"].enhance do
  FirstContent.create
  LegalText.write_missing
end
