class ProjectsController < ApplicationController
  def index
    @projects = Project.order(:name)
    @project = Project.new
  end

  def create
    @project = Project.new(project_params)
    @project.repo_path = File.expand_path(@project.repo_path) if @project.repo_path.present?

    if @project.save
      redirect_to projects_path, notice: "Project “#{@project.name}” added."
    else
      @projects = Project.order(:name)
      render :index, status: :unprocessable_entity
    end
  end

  def destroy
    Project.find(params[:id]).destroy
    redirect_to projects_path, notice: "Project removed (running sessions are untouched)."
  end

  private

  def project_params
    params.require(:project).permit(:name, :repo_path, :worktrees_root)
  end
end
