class Gestio::Tasks::AssignmentsController < Gestio::BaseController
  def create
    task = Task.find(params[:task_id])
    outcome = task.give_to(Current.member) ? {notice: t(".yours", name: task.name)} : {alert: t(".somebody_has_it")}
    redirect_to url_from(params[:back]) || gestio_tasks_path, status: :see_other, **outcome
  end
end
