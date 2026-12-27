# Stand for a model that public pages show, and for the pages that show it.
class SamplePost < ApplicationRecord
  self.table_name = "board_notices"

  include PubliclyShown

  shown_as "sp"

  def self.named(kind) = create!(kind:, subject_type: "Part", subject_id: "none")
end

# Stands for a model that is shown only as a piece of another.
class SamplePiece < ApplicationRecord
  self.table_name = "board_notices"

  include PubliclyShown

  def edge_tags = ["sp-#{subject_id.last 12}"]
end

class SamplePagesController < Public::BaseController
  prepend_before_action(only: :early) { @seen = [SamplePost.find(params[:id]).kind, cookies[:_other], session[:seen]] }

  def early = render(plain: @seen.inspect)
  def index = render(plain: SamplePost.listed.map(&:kind).join(","))
  def kinds = render(plain: SamplePost.pluck(:kind).join(","))
  def counted = render(plain: SamplePost.listed.count.to_s)
  def counted_and_listed = render(plain: [SamplePost.listed.count, *SamplePost.listed.map(&:kind)].join(","))
  def unlisted = render(plain: SamplePost.all.map(&:kind).join(","))
  def some = render(plain: SamplePost.where(subject_type: "Part").limit(3).map(&:kind).join(","))
  def nobody = render(plain: SamplePost.find_by(kind: "nobody").inspect)
  def one_and_nobody = render(plain: [SamplePost.find(params[:id]).kind, SamplePost.find_by(kind: "nobody").inspect].join(","))
  def newest = render(plain: SamplePost.where(subject_type: "Part").order(created_at: :desc).take.kind)
  def incidents = render(plain: Incident.pluck(:id).join(","))
  def by_hand = render(plain: SamplePost.connection.select_values("select kind from board_notices").join(","))
  def in_a_condition = render(plain: Part.where(id: SamplePost.where(kind: "a").select(:subject_id).limit(1)).to_a.inspect)
  def chosen = render(plain: SamplePost.where(id: params[:id], kind: "a").to_a.inspect)
  def joined = render(plain: Part.joins("JOIN \"board_notices\" ON true").first.name)
  def by_kind = render(plain: SamplePost.find_by!(kind: "a").kind)
  def photos = render(inline: "<% @photos.each do |photo| %><%= photo_tag photo %><% end %>", assigns: {photos: Photo.listed.with_web_versions})
  def photo = render(inline: "<%= photo_tag @photo %>", assigns: {photo: Photo.with_web_versions.find(params[:id])})
  def pieces = render(plain: SamplePiece.where(params.permit(:subject_id)).count.to_s)
  def one_and_kinds = render(plain: [SamplePost.find(params[:id]).kind, *SamplePost.pluck(:kind)].join(","))
  def address = render(plain: root_path)
  def show = render(plain: SamplePost.find(params[:id]).kind)
  def form = render(inline: "<%= csrf_meta_tags %><%= form_with(url: '/form') { it.submit } %>")
  def moved = redirect_to("/")
  def refused = render(plain: "No", status: :unprocessable_entity)
  def limited = head(:too_many_requests)
  def cookie_reader = render(plain: [cookies[:_other], request.cookies["_other"], request.headers["Cookie"]].inspect)
  def session_writer = session[:seen] = true
  def session_reader = render(plain: session[:seen].inspect)
end

module SamplePages
  private

  def with_sample_pages
    with_routing do |routes|
      routes.draw do
        get "posts", to: "sample_pages#index"
        get "posts/:id", to: "sample_pages#show"
        get "photos", to: "sample_pages#photos"
        get "photos/:id", to: "sample_pages#photo"
        get "pieces(/:subject_id)", to: "sample_pages#pieces"
        get "early/:id", to: "sample_pages#early"
        get "one_and_kinds/:id", to: "sample_pages#one_and_kinds"
        get "one_and_nobody/:id", to: "sample_pages#one_and_nobody"
        scope("(:locale)", locale: /ja/) do
          root to: "sample_pages#index"
          get "address", to: "sample_pages#address"
        end
        get "chosen/:id", to: "sample_pages#chosen"
        %w[kinds some newest incidents by_hand in_a_condition joined nobody by_kind unlisted counted counted_and_listed cookie_reader form moved refused limited session_writer session_reader].each { get it, to: "sample_pages##{it}" }
      end
      yield
    end
  end

  def tags_of(path)
    get path
    assert_response :success
    response.headers["cache-tag"].split(",")
  end
end
