class Gestio::Activities::TasksController < Gestio::BaseController
  before_action -> { @activity = Activity.dated.find(params[:activity_id]) }

  def index
    @task = Task.new
    show_list
  end

  def create
    @task = @activity.tasks.new(params.expect(task: %i[due_on name responsible_id]))
    return show_list(status: :unprocessable_content) unless @task.save

    redirect_to gestio_activity_tasks_path(@activity), status: :see_other, notice: t("gestio.pieces.saved", name: @task.name)
  end

  private

  def show_list(**)
    tasks = @activity.tasks.includes(:done_by, :responsible, :second_responsible)
    @done, undone = tasks.partition(&:done?)
    @list = Task::List.new(undone)
    render(:index, **)
  end
end
