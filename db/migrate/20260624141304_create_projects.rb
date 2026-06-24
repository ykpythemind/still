class CreateProjects < ActiveRecord::Migration[8.0]
  def change
    create_table :projects do |t|
      t.string :name, null: false
      t.string :repo_path, null: false
      t.string :worktrees_root

      t.timestamps
    end
  end
end
