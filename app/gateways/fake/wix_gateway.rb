class Fake::WixGateway < WixGateway
  include Fake::Recorder

  def self.text(*paragraphs) = {"nodes" => paragraphs.map { {"type" => "PARAGRAPH", "nodes" => [{"type" => "TEXT", "textData" => {"text" => it, "decorations" => []}}]} }}

  POSTS = [
    {"id" => "invented-post-1", "title" => "Sortida al mont Prova", "language" => "ca", "translationId" => "invented-pair", "firstPublishedDate" => "2021-05-02T01:00:00Z", "url" => {"path" => "/single-post/invented-1"}, "richContent" => text("Vam pujar al mont Prova.")},
    {"id" => "invented-post-2", "title" => "プルーバ山への遠足", "language" => "ja", "translationId" => "invented-pair", "firstPublishedDate" => "2021-05-03T01:00:00Z", "url" => {"path" => "/single-post/invented-2"}, "richContent" => text("プルーバ山に登りました。")},
    {"id" => "invented-post-3", "title" => "Tarda de jocs", "language" => "ca", "firstPublishedDate" => "2022-03-06T01:00:00Z", "url" => {"path" => "/single-post/invented-3"}, "richContent" => text("Vam jugar tota la tarda.")}
  ]
  EVENTS = [
    {"id" => "invented-event-1", "title" => "Sopar de prova", "slug" => "invented-event-1", "status" => "ENDED", "createdDate" => "2021-10-01T01:00:00Z", "updatedDate" => "2021-12-05T01:00:00Z",
     "dateAndTimeSettings" => {"startDate" => "2021-12-04T09:00:00Z", "endDate" => "2021-12-04T12:00:00Z"}, "registration" => {"type" => "TICKETING", "tickets" => {"highestPrice" => {"value" => "5000"}}}, "description" => text("Un sopar per a tothom.")}
  ]

  class_attribute :old_posts, default: POSTS
  class_attribute :old_events, default: EVENTS
  class_attribute :totals, default: {}

  def self.reset
    super
    self.old_posts, self.old_events, self.totals = POSTS, EVENTS, {}
  end

  private

  def page_of_posts(limit, offset) = page(:posts, old_posts, limit, offset)
  def page_of_events(limit, offset) = page(:events, old_events, limit, offset)

  def page(name, all, limit, offset)
    record(name, limit:, offset:)
    List.new(items: all.drop(offset).first(limit), total: totals.fetch(name, all.size))
  end
end
