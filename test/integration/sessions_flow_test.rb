require "test_helper"

# End-to-end web-layer test: routing, controllers, views and the
# create -> view -> stop(+worktree remove) flow.
#
# The tmux/worktree parts need a real git repo (SMOKE_REPO env) and tmux, and
# every page render needs the vendored xterm assets present (global importmap).
# Tests skip cleanly when those aren't available so CI stays green.
class SessionsFlowTest < ActionDispatch::IntegrationTest
  ASSET_FILES = [
    Rails.root.join("vendor/javascript/xterm.js"),
    Rails.root.join("vendor/javascript/addon-fit.js"),
    Rails.root.join("app/assets/stylesheets/xterm.css")
  ].freeze

  def assets_ready?
    ASSET_FILES.all? { |f| File.size?(f) }
  end

  def tmux_available?
    system("tmux", "-V", out: File::NULL, err: File::NULL)
  end

  setup do
    skip "vendor xterm assets first (see README setup)" unless assets_ready?
    @repo = ENV["SMOKE_REPO"]
  end

  test "sessions index renders" do
    get sessions_path
    assert_response :success
    assert_select "h1", text: /Sessions/
  end

  test "new session form renders" do
    get new_session_path
    assert_response :success
    assert_select "form"
    assert_select "input[type=radio][value=claude]"
  end

  test "projects index renders and a project can be created" do
    get projects_path
    assert_response :success

    skip "set SMOKE_REPO to a git repo" if @repo.blank?
    assert_difference -> { Project.count }, 1 do
      post projects_path, params: { project: { name: "itest", repo_path: @repo } }
    end
    assert_redirected_to projects_path
  end

  test "create session in a new worktree, view it, then stop and remove worktree" do
    skip "needs SMOKE_REPO + tmux" unless @repo.present? && tmux_available?

    project = Project.create!(name: "itest-wt-proj", repo_path: @repo)

    assert_difference -> { Session.count }, 1 do
      post sessions_path, params: { session: {
        name: "itest-sess", command_type: "shell", project_id: project.id,
        use_worktree: "1", branch: "itest-feature"
      } }
    end

    session = Session.order(:created_at).last
    assert_redirected_to session_path(session)
    assert_equal "itest-feature", session.branch
    sleep 0.3
    assert session.alive?, "tmux session should be alive after create"
    assert Dir.exist?(session.worktree_path), "worktree dir should exist on disk"

    get session_path(session)
    assert_response :success
    assert_select "[data-controller=terminal]"

    tmux_name = session.tmux_name
    worktree_path = session.worktree_path
    assert_difference -> { Session.count }, -1 do
      delete session_path(session, remove_worktree: "1")
    end
    assert_not Tmux.alive?(tmux_name), "tmux session should be killed"
    assert_not Dir.exist?(worktree_path), "worktree should be removed from disk"
  end
end
