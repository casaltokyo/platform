module AccessHelper
  FIELD = "block w-full rounded border border-gray-500 bg-white px-3 py-3 text-black"
  BUTTON = "w-full cursor-pointer rounded bg-[#002E5D] px-5 py-3 font-semibold text-white hover:bg-[#001f40]"
  SECOND_BUTTON = "w-full cursor-pointer rounded border border-[#002E5D] bg-white px-5 py-3 font-semibold text-[#002E5D] hover:bg-gray-100"

  def device_of(passkey) = passkey.device || t("open.unknown_device")
end
