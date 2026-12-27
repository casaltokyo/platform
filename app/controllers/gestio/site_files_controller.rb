class Gestio::SiteFilesController < Gestio::BaseController
  def index
    @files = one_page(SiteFile.latest, total: SiteFile.count)
  end

  # The editor of a text sends one, and gets its place in the list.
  def create
    site_file = SiteFile.new(wanted: params.expect(:wanted), upload: params.expect(:file))
    if site_file.save
      render html: helpers.tag.option(site_file.name, value: site_file.id)
    else
      render plain: site_file.errors.map(&:message).first, status: :unprocessable_content
    end
  end

  def destroy
    file = SiteFile.find(params[:id])
    file.destroy!
    redirect_to gestio_site_files_path, status: :see_other, notice: t(".deleted", name: file.name)
  end
end
