class Gestio::SiteFilesController < Gestio::BaseController
  IN_A_LIST = 50

  def index
    @page = [params[:page].to_i, 1].max
    @pages = [SiteFile.count.ceildiv(IN_A_LIST), 1].max
    @files = SiteFile.latest.limit(IN_A_LIST).offset((@page - 1) * IN_A_LIST)
  end

  # The editor of a text sends one, and gets its place in the list.
  def create
    site_file = SiteFile.new(upload: params.expect(:file))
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
