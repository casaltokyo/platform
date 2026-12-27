# Outside the part of the public site: the board shows its texts to others before that is on.
scope "(:locale)", locale: /ja/, module: :open do
  get "esborrany", to: "previews#show", as: :preview
  get "esborrany/pagines/:page_id", to: "member_previews#show", as: :page_preview
  get "esborrany/textos-legals/:legal_text_id", to: "member_previews#show", as: :legal_text_preview
  get "esborrany/noticies/:post_id", to: "member_previews#show", as: :post_preview
  get "esborrany/activitats/:activity_id", to: "member_previews#show", as: :activity_preview
end
