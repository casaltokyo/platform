module SocialDraftsHelper
  # The setting of a draft in words. Without a text of its own it follows the activity.
  def text_in_words(text) = text || t("gestio.social_drafts.follows_activity")

  def draft_name(draft) = t("gestio.social_drafts.name", network: draft.network_of.label, language: language_name(draft.language).downcase)

  def draft_length(draft, text)
    network = draft.network_of
    left = network.left_in(text)
    return t("gestio.social_drafts.length.free", length: network.length_of(text)) unless left
    return t("gestio.social_drafts.length.too_long", count: -left, longest: network.longest) if left.negative?

    t "gestio.social_drafts.length.fits", length: network.length_of(text), longest: network.longest
  end

  def social_picture_path(post, network, **)
    gestio_social_post_picture_path(post, network.name, photo: post.picture.id, **)
  end
end
