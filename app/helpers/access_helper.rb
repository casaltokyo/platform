module AccessHelper
  def access_in_words(record, child:)
    t record.exported ? "exported" : "opened", scope: "gestio.families.show", who: record.who || t("gestio.families.show.the_family"), child:, time: l(record.created_at, format: :long)
  end

  def device_of(passkey) = passkey.device || t("open.unknown_device")
end
