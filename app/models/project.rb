class Project < ApplicationRecord
  has_many :sessions, dependent: :nullify

  validates :name, presence: true
  validates :repo_path, presence: true
  validate :repo_path_must_be_git_repo

  # Where new worktrees for this project are created.
  def worktrees_dir
    worktrees_root.presence || File.join(repo_path, ".worktrees")
  end

  private

  def repo_path_must_be_git_repo
    return if repo_path.blank?

    git_marker = File.join(File.expand_path(repo_path), ".git")
    return if File.exist?(git_marker) # a directory for a normal repo, a file for a worktree

    errors.add(:repo_path, "is not a git repository (no .git found at #{repo_path})")
  end
end
