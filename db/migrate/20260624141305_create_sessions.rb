class CreateSessions < ActiveRecord::Migration[8.0]
  def change
    create_table :sessions do |t|
      t.string :name, null: false
      t.references :project, null: true, foreign_key: true
      t.string :command_type, null: false, default: "claude"
      t.string :command, null: false
      t.string :working_directory, null: false
      t.string :branch
      t.string :worktree_path
      t.string :tmux_name, null: false

      t.timestamps
    end
    add_index :sessions, :tmux_name, unique: true
  end
end
