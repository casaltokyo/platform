# Everywhere that some words are kept: every column of every table, decrypted where there is a model, the files of both
# stores, the second copy and the jobs that wait. A new table or column is looked at without being named here.
module EverythingKept
  private

  # Such as ["messages.body", "files"].
  def kept(*words)
    look = ->(value) { value.to_s.then { |text| words.any? { text.b.include? it.b } } }
    columns_with(&look) + [
      ("files" if stored_files.any? { look.call(File.binread(it)) }),
      ("second copy" if Fake::R2Gateway.files.values.any?(&look)),
      ("jobs" if enqueued_jobs.any? { look.call(it["arguments"]) })
    ].compact
  end

  def columns_with
    Rails.application.eager_load!
    connection = ActiveRecord::Base.connection
    connection.tables.sort.flat_map do |table|
      rows = connection.select_all("SELECT * FROM #{connection.quote_table_name table}").to_a
      model = ApplicationRecord.descendants.find { it.table_name == table && it.base_class? && it.encrypted_attributes.present? }
      rows += model.unscoped.map { |record| model.encrypted_attributes.to_h { [it.to_s, record[it]] } } if model
      rows.flat_map { |row| row.filter_map { |column, value| "#{table}.#{column}" if yield value } }.uniq.sort
    end
  end

  # Those of the rows, because the tests that run at the same time share the folder, and those on the disk that have no
  # row any more are the ones that a deletion would leave.
  def stored_files = @_written.to_a.select { File.exist? it }

  # The files that are written in the block count for stored_files, also once their rows are gone.
  def watching_files
    @_written = Set.new
    written = @_written
    subscriber = ActiveSupport::Notifications.subscribe("service_upload.active_storage") do |event|
      %i[public test].each { |store| written << ActiveStorage::Blob.services.fetch(store).path_for(event.payload[:key]) }
    end
    yield
  ensure
    ActiveSupport::Notifications.unsubscribe subscriber
  end
end
