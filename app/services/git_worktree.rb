require "open3"

# Wrapper around `git worktree`. Every shell-out uses an argv array.
class GitWorktree
  class Error < StandardError; end

  class << self
    # Create a worktree at `path`. Reuses `branch` if it already exists,
    # otherwise creates it (optionally from `base`).
    def add(repo:, path:, branch:, base: nil)
      if branch_exists?(repo, branch)
        git!(repo, "worktree", "add", path, branch)
      else
        args = ["worktree", "add", path, "-b", branch]
        args << base if base.present?
        git!(repo, *args)
      end
      path
    end

    # Destructive: also deletes the working tree on disk (uncommitted changes lost).
    def remove(repo:, path:)
      git!(repo, "worktree", "remove", path, "--force")
      true
    end

    def list(repo)
      out, _err, status = git(repo, "worktree", "list", "--porcelain")
      status.success? ? parse(out) : []
    end

    def branch_exists?(repo, branch)
      _o, _e, status = git(repo, "rev-parse", "--verify", "--quiet", "refs/heads/#{branch}")
      status.success?
    end

    private

    def git!(repo, *args)
      out, err, status = git(repo, *args)
      raise Error, "git #{args.join(' ')} failed: #{err.presence || out}" unless status.success?

      out
    end

    def git(repo, *args)
      Open3.capture3("git", "-C", repo.to_s, *args)
    end

    def parse(out)
      out.split("\n\n").filter_map do |block|
        fields = {}
        block.each_line do |line|
          key, _, value = line.strip.partition(" ")
          fields[key] = value
        end
        next if fields["worktree"].blank?

        { path: fields["worktree"], branch: fields["branch"].to_s.sub("refs/heads/", "") }
      end
    end
  end
end
