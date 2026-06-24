class Session < ApplicationRecord
  COMMAND_TYPES = %w[claude shell custom].freeze

  belongs_to :project, optional: true

  validates :name, presence: true
  validates :command, presence: true
  validates :working_directory, presence: true
  validates :tmux_name, presence: true, uniqueness: true
  validates :command_type, inclusion: { in: COMMAND_TYPES }

  # Live state lives in tmux, not the DB.
  def alive?
    Tmux.alive?(tmux_name)
  end

  def worktree?
    worktree_path.present?
  end
end
