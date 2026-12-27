# Each start of the server prepares the database, so a new one and an old one both get it.
Rake::Task["db:prepare"].enhance { FirstContent.create }
