module AccessHelper
  def device_of(passkey) = passkey.device || t("open.unknown_device")
end
