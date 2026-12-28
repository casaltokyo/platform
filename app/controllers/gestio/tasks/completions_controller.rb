class Gestio::Tasks::CompletionsController < Gestio::BaseController
  before_action -> { @task = Task.find(params[:task_id]) }

  def create
    @task.finish(by: Current.member)
    redirect_to url_from(params[:back]) || gestio_tasks_path, status: :see_other, notice: t(".done", name: @task.name)
  end

  def destroy
    outcome = @task.take_back ? {notice: t(".taken_back", name: @task.name)} : {alert: t(".cannot_go_back")}
    redirect_to url_from(params[:back]) || gestio_tasks_path, status: :see_other, **outcome
  end
end
