scope "(:locale)", locale: /ja/, module: :open do
  part :classes do
    resource :class_request, path: "classes-de-catala/peticio", path_names: {new: "formulari"}, only: %i[new create show]
  end

  # Outside the part, because whoever has a pack keeps it while the part is off, and so does their teacher.
  resource :lesson_pack, path: "el-meu-paquet", only: :show
  resource :lesson_pack_confirmation, path: "el-meu-paquet/confirmacio", only: :create
  resources :lessons, path: "les-classes-que-faig", only: %i[index create destroy]
end

namespace :gestio do
  resources :lesson_packs, path: "paquets-de-classes", path_names: {new: "nou"}, only: %i[index new create show update] do
    scope module: :lesson_packs do
      resource :cancellation, path: "anullacio", only: :create
      resource :stop, path: "final", path_names: {new: "formulari"}, only: %i[new create]
      resources :lessons, path: "classes", only: %i[create destroy]
      resources :teacher_links, path: "enllacos", only: %i[create destroy]
    end
  end
  resources :pack_offers, path: "preus-de-classes", path_names: {new: "nou", edit: "canvis"}, except: :show
end
