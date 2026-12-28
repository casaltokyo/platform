# Outside any part: a family can always delete what the Casal has about it.
scope "(:locale)", locale: /ja/, module: :open do
  resource :family_deletion, path: "compte/familia/baixa", only: %i[show create]
end
