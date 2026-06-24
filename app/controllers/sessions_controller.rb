class SessionsController < ApplicationController
  def index
    @sessions = Session.includes(:project).order(created_at: :desc)
    @projects = Project.order(:name)
  end

  def new
    @projects = Project.order(:name)
    @session = Session.new(command_type: "claude")
  end

  def create
    @session = build_session_record
    unless @session.valid?
      @projects = Project.order(:name)
      return render :new, status: :unprocessable_entity
    end

    create_worktree_if_requested
    Tmux.create(name: @session.tmux_name, cwd: @session.working_directory, argv: @argv)
    @session.save!

    redirect_to session_path(@session), notice: "Session started (tmux: #{@session.tmux_name})."
  rescue GitWorktree::Error, Tmux::Error => e
    rollback_failed_create
    @projects = Project.order(:name)
    @session ||= Session.new(command_type: param(:command_type).presence || "claude")
    @session.errors.add(:base, e.message)
    render :new, status: :unprocessable_entity
  end

  def show
    @session = Session.find(params[:id])
  end

  def destroy
    @session = Session.find(params[:id])
    Tmux.kill(@session.tmux_name) if @session.alive?

    also_remove = remove_worktree_requested?
    worktree_error = remove_worktree! if also_remove
    @session.destroy

    if worktree_error
      redirect_to sessions_path, alert: "Session stopped; worktree removal failed: #{worktree_error}"
    else
      redirect_to sessions_path,
                  notice: also_remove ? "Session stopped and worktree removed." : "Session stopped."
    end
  end

  private

  # Builds (but does not save) the Session and stashes side-effect inputs.
  # No git/tmux side effects happen here, so we can validate first.
  def build_session_record
    project = Project.find_by(id: param(:project_id).presence)
    type = param(:command_type).presence || "claude"
    command, @argv = command_and_argv(type)

    @want_worktree = project && param(:use_worktree) == "1" && param(:branch).present?
    @worktree_project = project

    working_dir, branch, worktree_path = computed_paths(project)

    Session.new(
      name: param(:name).presence || default_name(type),
      project: project,
      command_type: type,
      command: command,
      working_directory: working_dir,
      branch: branch,
      worktree_path: worktree_path,
      tmux_name: "still-#{SecureRandom.hex(4)}"
    )
  end

  def computed_paths(project)
    if @want_worktree
      branch = param(:branch).strip
      validate_branch!(branch)
      path = File.join(project.worktrees_dir, branch.tr("/", "-"))
      [path, branch, path]
    elsif project
      [project.repo_path, nil, nil]
    else
      dir = param(:working_directory).presence || Dir.home
      [File.expand_path(dir), nil, nil]
    end
  end

  # Returns [human-readable command, argv for tmux].
  def command_and_argv(type)
    case type
    when "shell"
      ["#{user_shell} -l", [user_shell, "-l"]]
    when "custom"
      cmd = param(:custom_command).to_s.strip
      [cmd, [user_shell, "-lc", cmd]]
    else
      ["claude", [user_shell, "-lc", "claude"]]
    end
  end

  def create_worktree_if_requested
    return unless @want_worktree

    GitWorktree.add(repo: @worktree_project.repo_path, path: @session.worktree_path,
                    branch: @session.branch, base: param(:base_ref).presence)
  end

  def rollback_failed_create
    path = @session&.worktree_path
    return unless @want_worktree && path && Dir.exist?(path)

    GitWorktree.remove(repo: @worktree_project.repo_path, path: path)
  rescue GitWorktree::Error
    # best effort
  end

  def remove_worktree_requested?
    params[:remove_worktree] == "1" && @session.worktree? && @session.project.present?
  end

  def remove_worktree!
    GitWorktree.remove(repo: @session.project.repo_path, path: @session.worktree_path)
    nil
  rescue GitWorktree::Error => e
    e.message
  end

  def validate_branch!(branch)
    return if branch.match?(%r{\A[\w.\-/]+\z})

    raise GitWorktree::Error, "Invalid branch name: #{branch.inspect}"
  end

  def user_shell
    ENV["SHELL"].presence || "/bin/zsh"
  end

  def default_name(type)
    "#{type}-#{Time.current.strftime('%H%M%S')}"
  end

  def param(key)
    params.dig(:session, key)
  end
end
