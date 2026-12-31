require "../spec_helper"

FAKE_CLAUDE_DIR = SPEC_FIXTURES / "bin"

record FakeClaudeRun,
  status : Int32,
  output : String,
  pid : Int64,
  ppid : Int64,
  args : Array(String),
  settings : String,
  sigpipe_probe : Int32

# Launches against the fake claude in spec/fixtures/bin. PATH holds only that
# directory and the system ones, so the real claude cannot be reached, and the
# fake's marker is required before anything else is read: a launch that
# reached some other claude fails here instead of passing.
def run_with_fake_claude(
  args : Array(String),
  exit_code : Int32 = 0,
  extra_env : Hash(String, String) = {} of String => String,
) : FakeClaudeRun
  File.chmod(FAKE_CLAUDE_DIR / "claude", 0o755)
  record_dir = Path[Dir.tempdir] / "fake-claude-#{Random.rand(1_000_000)}"
  marker = Path[Dir.tempdir] / "fake-claude-#{Random.rand(1_000_000)}.marker"

  begin
    result = run_binary(
      args,
      extra_env: {
        "PATH"               => "#{FAKE_CLAUDE_DIR}:/usr/bin:/bin",
        "FAKE_CLAUDE_OUT"    => record_dir.to_s,
        "FAKE_CLAUDE_MARKER" => marker.to_s,
        "FAKE_CLAUDE_EXIT"   => exit_code.to_s,
      }.merge(extra_env),
    )

    File.exists?(marker).should be_true

    FakeClaudeRun.new(
      status: result[:status],
      output: result[:output],
      pid: File.read(record_dir / "pid").strip.to_i64,
      ppid: File.read(record_dir / "ppid").strip.to_i64,
      args: File.read(record_dir / "args").split('\0', remove_empty: true),
      settings: File.read(record_dir / "settings"),
      sigpipe_probe: File.read(record_dir / "sigpipe").strip.to_i,
    )
  ensure
    FileUtils.rm_rf(record_dir.to_s)
    File.delete(marker) if File.exists?(marker)
  end
end

# Runs with only the fake claude in reach, and requires that it never started.
def run_without_reaching_claude(folders : NameFolders, args : Array(String))
  File.chmod(FAKE_CLAUDE_DIR / "claude", 0o755)
  marker = folders.root / "claude-started"
  result = run_binary(
    args,
    extra_env: folders.env.merge({
      "PATH"               => "#{FAKE_CLAUDE_DIR}:/usr/bin:/bin",
      "FAKE_CLAUDE_OUT"    => (folders.root / "claude-record").to_s,
      "FAKE_CLAUDE_MARKER" => marker.to_s,
      "FAKE_CLAUDE_EXIT"   => "0",
    }),
  )
  File.exists?(marker).should be_false
  result
end

describe "launch" do
  describe "a persona name stays inside the personas folder" do
    {
      "launching"         => [] of String,
      "with --resume"     => ["--resume", "abc-123"],
      "with --dry-run"    => ["--dry-run"],
      "with --session-id" => ["--session-id", "abc-123"],
      "with -p"           => ["-p", "Hello"],
    }.each do |label, flags|
      it "refuses '..' #{label}" do
        with_name_folders do |folders|
          beside = folders.config / "beside.toml"
          File.write(beside, old_persona("beside-marker"))

          {"../beside", "team/../../beside", "../missing"}.each do |name|
            expect_refused(run_without_reaching_claude(folders, [name] + flags), "Persona", name)
          end
          expect_untouched(beside, old_persona("beside-marker"))
        end
      end
    end

    WORKING_NAMES.each do |label, name|
      it "launches #{label}" do
        with_name_folders do |folders|
          seed_working_persona(folders, name)

          run = run_with_fake_claude([name], extra_env: folders.env)

          run.status.should eq(0)
          run.args.should contain(name)
        end
      end
    end

    it "keeps a name that starts with / inside the folder" do
      with_name_folders do |folders|
        outside = folders.elsewhere / "full.toml"
        File.write(outside, old_persona("outside-marker"))
        name = (folders.elsewhere / "full").to_s
        name.should start_with("/")

        result = run_without_reaching_claude(folders, [name])

        result[:status].should eq(1)
        result[:error].should contain("Unknown persona '#{name}'")
        (result[:output] + result[:error]).should_not contain("outside-marker")

        inside = folders.personas / "#{name}.toml"
        Dir.mkdir_p(inside.parent)
        File.write(inside, current_persona("inside-marker"))

        run = run_with_fake_claude([name], extra_env: folders.env)

        run.args.should contain("inside-marker")
        expect_untouched(outside, old_persona("outside-marker"))
      end
    end

    it "keeps a name that starts with ~ inside the folder" do
      with_name_folders do |folders|
        outside = folders.home / "mine.toml"
        File.write(outside, old_persona("outside-marker"))

        result = run_without_reaching_claude(folders, ["~/mine"])

        result[:status].should eq(1)
        result[:error].should contain("Unknown persona '~/mine'")
        (result[:output] + result[:error]).should_not contain("outside-marker")

        Dir.mkdir_p(folders.personas / "~")
        File.write(folders.personas / "~" / "mine.toml", current_persona("inside-marker"))

        run = run_with_fake_claude(["~/mine"], extra_env: folders.env)

        run.args.should contain("inside-marker")
        expect_untouched(outside, old_persona("outside-marker"))
      end
    end
  end

  describe "interactive persona" do
    it "replaces itself with claude" do
      run = run_with_fake_claude(["test-basic"])

      run.ppid.should eq(Process.pid)
    end

    it "exits with claude's exit status" do
      run = run_with_fake_claude(["test-basic"], exit_code: 7)

      run.status.should eq(7)
    end

    it "keeps the launch banner written before claude replaces it" do
      run = run_with_fake_claude(["test-basic"])

      run.output.should contain("Launching persona: test-basic")
    end

    it "gives claude the default SIGPIPE disposition" do
      run = run_with_fake_claude(["test-basic"])

      # The fake's probe: 141 when a writer dies of SIGPIPE, 1 when it is ignored.
      run.sigpipe_probe.should eq(141)
    end

    it "passes the session id to claude in inline settings" do
      session_id = "aaaaaaaa-bbbb-4ccc-9ddd-eeeeeeeeeeee"
      run = run_with_fake_claude(["test-basic", "--session-id", session_id])

      settings = JSON.parse(run.settings)
      settings["env"]["CLAUDE_CLI_SESSION_ID"].as_s.should eq(session_id)
    end

    it "hands claude a host's overrides after the persona's flags" do
      host = %({"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"allow"}]}]}})
      run = run_with_fake_claude([
        "test-full", "--vibe",
        "--disallowed-tools", "AskUserQuestion,EnterPlanMode",
        "--settings", host,
      ])

      last = run.args.rindex("--disallowed-tools").not_nil!
      last.should be > run.args.index("--disallowed-tools").not_nil!
      run.args[last + 1, 2].should eq(["AskUserQuestion", "EnterPlanMode"])

      settings = JSON.parse(run.settings)
      settings["hooks"]["PermissionRequest"][0]["hooks"][0]["command"].as_s.should eq("allow")
      settings["env"]["CLAUDE_CLI_SESSION_ID"].as_s.should_not be_empty
    end

    it "passes the persona's env to claude in inline settings" do
      run = run_with_fake_claude(["test-env"])

      env = JSON.parse(run.settings)["env"]
      env["CLAUDE_CODE_SUBAGENT_MODEL"].as_s.should eq("sonnet")
      env["PERSONA_ONLY"].as_s.should eq("kept")
    end

    it "keeps the session id over a persona env that sets one" do
      session_id = "aaaaaaaa-bbbb-4ccc-9ddd-eeeeeeeeeeee"
      run = run_with_fake_claude(["test-env", "--session-id", session_id])

      JSON.parse(run.settings)["env"]["CLAUDE_CLI_SESSION_ID"].as_s.should eq(session_id)
    end

    it "lets a host's --settings env override a persona env key" do
      run = run_with_fake_claude(["test-env", "--settings", %({"env":{"CLAUDE_CODE_SUBAGENT_MODEL":"haiku"}})])

      env = JSON.parse(run.settings)["env"]
      env["CLAUDE_CODE_SUBAGENT_MODEL"].as_s.should eq("haiku")
      env["PERSONA_ONLY"].as_s.should eq("kept")
    end
  end

  describe "print mode" do
    it "replaces itself with claude and exits with its status" do
      run = run_with_fake_claude(["test-basic", "-p", "Hello"], exit_code: 3)

      run.ppid.should eq(Process.pid)
      run.status.should eq(3)
      run.args.should contain("--print")
      run.args.should_not contain("--settings")
    end

    it "passes the persona's env in inline settings" do
      run = run_with_fake_claude(["test-env", "-p", "Hello"])

      JSON.parse(run.settings)["env"]["CLAUDE_CODE_SUBAGENT_MODEL"].as_s.should eq("sonnet")
    end
  end

  describe "generate" do
    it "replaces itself with claude" do
      run = run_with_fake_claude(["generate"])

      run.ppid.should eq(Process.pid)
      run.output.should contain("Claude Persona Generator")
    end
  end
end
