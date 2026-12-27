# Stands for R2 in development and in tests, with the same answers.
class PublicFilesController < ApplicationController
  include ActiveStorage::FileServer

  skip_before_action :no_store

  def show
    blob = ActiveStorage::Blob.find_by(key: params[:key], service_name: PublicFile::STORE)
    raise ActionController::RoutingError, "Not Found" unless blob

    headers = PublicFile.headers_of(blob)
    response.headers["Cache-Control"] = headers["Cache-Control"]
    serve_file PublicFile.store.path_for(blob.key), content_type: headers["Content-Type"], disposition: headers["Content-Disposition"]
  end
end
