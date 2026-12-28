part :public_site do
  scope "(:locale)", locale: /ja/, format: false do
    root "public/pages#show"

    get "blog", to: "public/posts#index", as: :posts
    # The first page has one address, without a number.
    get "blog/pagina/:page", to: "public/posts#index", as: :posts_page, page: /[2-9]|[1-9]\d{1,3}/
    get "blog/:slug", to: "public/posts#show", as: :post
  end

  get "robots.txt", to: "public/robots#show", as: :robots, format: false, defaults: {format: :text}
  get "sitemap.xml", to: "public/sitemaps#show", as: :sitemap, format: false, defaults: {format: :xml}
end

namespace :gestio do
  # For every record with texts in each language. The controllers find it by the parameter in front:
  # page_id, post_id.
  concern :texts do
    resources :texts, path: "textos", only: %i[show update destroy], param: :language, language: Regexp.union(Edition::LANGUAGES) do
      scope module: :texts do
        resource :publication, path: "publicacio", only: %i[update destroy]
        resource :photo_check, path: "persones", only: %i[show create]
        resource :translation, path: "traduccio", only: %i[show create update destroy]
        resource :source_check, path: "revisio", only: :update
        resources :blocks, path: "blocs", path_names: {new: "nou/:kind"}, only: :new, constraints: {kind: Regexp.union(Block::KINDS)}
        resources :editions, path: "versions", only: %i[index show] do
          resource :return, path: "tornada", only: :create
        end
      end
    end
  end

  concern :with_texts do
    resource :duplicate, path: "duplicat", only: :create
    resource :visibility, path: "visibilitat", only: %i[create destroy]
    resources :preview_links, path: "enllacos-de-prova", only: %i[create destroy]
    resources :short_addresses, path: "adreces-curtes", only: %i[create destroy]
    concerns :texts
  end

  resources :legal_texts, path: "textos-legals", only: :index, concerns: :texts

  resources :newsletter_issues, path: "butlletins", only: %i[index create update destroy], concerns: :texts do
    resource :duplicate, path: "duplicat", only: :create
    scope module: :newsletter_issues do
      resource :preview, path: "mostra", only: :show
      resource :sending, path: "enviament", only: :create
      resource :trial, path: "prova", only: :create
    end
  end

  resources :announcements, path: "anuncis", only: %i[index create update destroy], concerns: :texts do
    resource :duplicate, path: "duplicat", only: :create
  end

  with_options only: %i[index create update destroy], concerns: :with_texts do
    resources :pages, path: "pagines"
    resources :posts, path: "noticies"
    resources :activities, path: "activitats"
  end

  resources :menu_entries, path: "menu", path_names: {new: "nova", edit: "canvis"}, except: :show do
    resource :position, path: "lloc", only: :update, module: :menu_entries
    resource :visibility, path: "visibilitat", only: %i[create destroy], module: :menu_entries
  end
end
