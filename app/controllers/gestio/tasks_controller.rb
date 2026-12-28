class Gestio::TasksController < Gestio::BaseController
  LAST_DONE = 10

  before_action -> { @task = Task.find(params[:id]) }, only: %i[edit update destroy]

  helper_method :list_path

  def index
    @task = Task.new(responsible: Current.member)
    show_list
  end

  def create
    @task = Task.new(params.expect(task: %i[due_on name responsible_id]))
    return show_list(status: :unprocessable_content) unless @task.save

    redirect_to gestio_tasks_path, status: :see_other, notice: t("gestio.pieces.saved", name: @task.name)
  end

  def edit
  end

  def update
    return render(:edit, status: :unprocessable_content) unless @task.save_settings(task_params, read: params[:settings_read], by: Current.member)

    redirect_to list_path, status: :see_other, notice: t("gestio.pieces.saved", name: @task.name)
  end

  # What the application asked for ends only when it is done.
  def destroy
    return redirect_to(edit_gestio_task_path(@task), status: :see_other, alert: t(".asked_by_application")) if @task.asked_by_application?

    @task.destroy!
    redirect_to list_path, status: :see_other, notice: t("gestio.pieces.deleted", name: @task.name)
  end

  private

  # Of the member who looks, and those that nobody has. Everybody's on request.
  def show_list(**)
    @everybody = params[:de] == "tothom"
    tasks = with_subjects(Task.waiting).select { @everybody || it.nobody? || it.people.include?(Current.member) }
    @list = Task::List.new(tasks)
    done = @everybody ? Task.done : Task.done.where(done_by: Current.member)
    @done = with_subjects(done.order(done_at: :desc).limit(LAST_DONE))
    render(:index, **)
  end

  def with_subjects(tasks)
    tasks.includes(:done_by, :responsible, :second_responsible, :subject).to_a.tap do |all|
      ActiveRecord::Associations::Preloader.new(records: all.filter_map(&:activity).uniq, associations: :current_editions).call
    end
  end

  def list_path = @task.activity ? gestio_activity_tasks_path(@task.activity) : gestio_tasks_path

  # The name of what the application asked for is not of the member.
  def task_params = params.expect(task: %i[details due_on responsible_id role second_responsible_id] + (@task.asked_by_application? ? [] : [:name]))
end
