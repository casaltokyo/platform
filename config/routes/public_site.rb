part :public_site do
  scope "(:locale)", locale: /ja/ do
    root "public/home#show"
  end
end
