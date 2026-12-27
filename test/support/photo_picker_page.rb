# A page with a form of any part, with the picker in it.
module PhotoPickerPage
  class Piece
    include ActiveModel::Model

    attr_accessor :cover_id, :photo_ids, :title

    def self.model_name = ActiveModel::Name.new(self, nil, "Piece")
  end

  class PiecesController < Gestio::BaseController
    def new = show(Piece.new(photo_ids: params[:photo_ids]))

    def create = show(Piece.new(params.expect(piece: [:title, :cover_id, photo_ids: []])), sent: true)

    private

    def show(piece, sent: false)
      render layout: "gestio", formats: :html, locals: {piece:, sent:}, status: (sent ? :unprocessable_content : :ok), inline: <<~ERB
        <% content_for :title, "Peça" %>
        <% if sent %><p id="sent"><%= {title: piece.title, photos: Photo.chosen(piece.photo_ids).map(&:description_ca), cover: Photo.chosen(piece.cover_id).map(&:description_ca)}.to_json %></p><% end %>
        <%= form_with model: piece, url: "/gestio/peces", class: "flex flex-col gap-6" do |form| %>
          <%= form.label :title, "Títol" %><%= form.text_field :title, class: GestioHelper::FIELD %>
          <%= photo_picker form, :photo_ids, label: "Fotos" %>
          <%= photo_picker form, :cover_id, label: "Portada", multiple: false %>
          <%= form.submit "Desa la peça", class: GestioHelper::BUTTON %>
        <% end %>
      ERB
    end
  end

  def before_setup
    super
    # Drawing marks them as loaded, so a process that has not used them yet would have only these.
    Rails.application.reload_routes_unless_loaded
    routes = Rails.application.routes
    routes.disable_clear_and_finalize = true
    routes.draw do
      get "gestio/peces", to: PiecesController.action(:new)
      post "gestio/peces", to: PiecesController.action(:create)
    end
  ensure
    routes.disable_clear_and_finalize = false
  end

  def after_teardown
    super
    Rails.application.reload_routes!
  end
end
