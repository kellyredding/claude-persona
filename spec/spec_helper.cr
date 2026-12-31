require "spec"
require "file_utils"

# The fixture tree is a read-only master. Specs run against a copy in a
# temporary directory rather than pointing the binary at the checked-in files
# directly: launching a persona rewrites any file whose version is behind the
# binary, so a suite aimed at the fixtures themselves would mutate tracked
# files the moment those two disagreed.
SPEC_FIXTURES        = Path[__DIR__] / "fixtures"
SPEC_CLAUDE_FIXTURES = SPEC_FIXTURES / "claude"

SPEC_CONFIG_DIR = Path.new(Dir.tempdir) /
                  "claude-persona-test-#{Random.rand(100000)}"

def seed_spec_config_dir
  FileUtils.rm_rf(SPEC_CONFIG_DIR.to_s)
  Dir.mkdir_p(SPEC_CONFIG_DIR.to_s)
  FileUtils.cp_r(
    (SPEC_FIXTURES / "personas").to_s,
    (SPEC_CONFIG_DIR / "personas").to_s,
  )
  FileUtils.cp_r(
    (SPEC_FIXTURES / "mcp").to_s,
    (SPEC_CONFIG_DIR / "mcp").to_s,
  )
end

seed_spec_config_dir

# Set before requiring the module: CONFIG_DIR is a constant, so it is
# evaluated once at require time and cannot pick these up afterwards.
ENV["CLAUDE_PERSONA_CONFIG_DIR"] = SPEC_CONFIG_DIR.to_s
ENV["CLAUDE_USER_CONFIG_PATH"] = (SPEC_CLAUDE_FIXTURES / "user-claude.json").to_s
ENV["CLAUDE_PROJECT_CONFIG_PATH"] = (SPEC_CLAUDE_FIXTURES / "project-claude.json").to_s

# Skip CLI auto-run when loading module for specs
ENV["CLAUDE_PERSONA_SKIP_CLI"] = "1"

require "../src/claude_persona"

# Helper to read fixture files
def fixture_path(relative_path : String) : Path
  SPEC_FIXTURES / relative_path
end

def read_fixture(relative_path : String) : String
  File.read(fixture_path(relative_path))
end

# Helper for running the binary in integration tests
# __DIR__ is the spec/ directory, so we go up one level to find build/
BINARY_PATH = Path[__DIR__].parent / "build" / "claude-persona"

def run_binary(
  args : Array(String) = [] of String,
  stdin : String? = nil,
  extra_env : Hash(String, String) = {} of String => String,
) : NamedTuple(output: String, error: String, status: Int32)
  unless File.exists?(BINARY_PATH)
    raise "Binary not found at #{BINARY_PATH}. Run 'make dev' first."
  end

  # Unset skip cli if it was set. Crystal merges `env` into the parent's
  # environment rather than replacing it, so leaving this set would reach
  # the binary under test and make it exit without running anything.
  ENV.delete("CLAUDE_PERSONA_SKIP_CLI")

  input_io : Process::Stdio = Process::Redirect::Close
  if stdin
    input_io = IO::Memory.new(stdin)
  end

  base_env = {
    "CLAUDE_PERSONA_CONFIG_DIR"  => SPEC_CONFIG_DIR.to_s,
    "CLAUDE_USER_CONFIG_PATH"    => (SPEC_CLAUDE_FIXTURES / "user-claude.json").to_s,
    "CLAUDE_PROJECT_CONFIG_PATH" => (SPEC_CLAUDE_FIXTURES / "project-claude.json").to_s,
    "HOME"                       => ENV["HOME"],
    "PATH"                       => ENV["PATH"],
  }
  merged_env = base_env.merge(extra_env)

  process = Process.new(
    BINARY_PATH.to_s,
    args: args,
    input: input_io,
    output: Process::Redirect::Pipe,
    error: Process::Redirect::Pipe,
    env: merged_env,
  )

  # Read output streams
  output_content = process.output.gets_to_end
  error_content = process.error.gets_to_end

  status = process.wait

  {
    output: output_content,
    error:  error_content,
    status: status.exit_code,
  }
end

# Runs the binary once per line of a `while read` loop that hands it the loop's
# stdin, as a host's script does, returning what the loop printed. Each line
# is written only after the binary has run for the one before, so the loop's
# next read always meets an empty pipe, however long the binary takes.
def run_in_read_loop(args : Array(String)) : NamedTuple(output: String, error: String)
  unless File.exists?(BINARY_PATH)
    raise "Binary not found at #{BINARY_PATH}. Run 'make dev' first."
  end

  script = <<-SH
    ran=$(mktemp -d)
    for line in one two three; do
      echo "$line"
      for _ in $(seq 100); do [ -e "$ran/$line" ] && break; sleep 0.05; done
      sleep 0.2
    done |
      while IFS= read -r line; do
        echo "got $line"; "$BIN" "$@" > /dev/null; touch "$ran/$line"
      done
    rm -rf "${ran:?}"
    SH
  output = IO::Memory.new
  error = IO::Memory.new
  Process.run(
    "/bin/bash",
    args: ["-c", script, "bash"] + args,
    output: output,
    error: error,
    env: {
      "BIN"                       => BINARY_PATH.to_s,
      "CLAUDE_PERSONA_CONFIG_DIR" => SPEC_CONFIG_DIR.to_s,
      "CLAUDE_PERSONA_SKIP_CLI"   => nil,
    } of String => String?,
  )
  {output: output.to_s, error: error.to_s}
end

# Runs one of the repository's scripts, or a tool a spec needs, in a folder and
# with changes to the environment, giving both its streams together.
def run_script(
  command : String,
  args : Array(String),
  chdir : Path,
  env : Hash(String, String?),
) : NamedTuple(output: String, status: Int32)
  output = IO::Memory.new
  status = Process.run(
    command,
    args: args,
    env: env,
    chdir: chdir.to_s,
    input: Process::Redirect::Close,
    output: output,
    error: output,
  )
  {output: output.to_s, status: ClaudePersona::CLI.exit_code_for(status)}
end

# Run the binary against a throwaway config directory, for examples that need
# to observe what a command wrote rather than what the shared fixtures hold.
def with_temp_config_dir(&)
  temp_dir = Path[Dir.tempdir] / "claude-persona-test-#{Random.rand(100000)}"
  Dir.mkdir_p(temp_dir / "personas")
  Dir.mkdir_p(temp_dir / "mcp")

  begin
    yield temp_dir
  ensure
    FileUtils.rm_rf(temp_dir.to_s) if Dir.exists?(temp_dir)
  end
end

def run_with_temp_config(
  config_dir : Path,
  args : Array(String),
) : NamedTuple(output: String, error: String, status: Int32)
  run_binary(
    args,
    extra_env: {"CLAUDE_PERSONA_CONFIG_DIR" => config_dir.to_s},
  )
end

# Made-up folders for the name specs: a config folder, a home, somewhere for
# links to point, and the two Claude config files.
record NameFolders, root : Path do
  def config : Path
    root / "config"
  end

  def personas : Path
    config / "personas"
  end

  def mcp : Path
    config / "mcp"
  end

  def home : Path
    root / "home"
  end

  def elsewhere : Path
    root / "elsewhere"
  end

  def env : Hash(String, String)
    {
      "HOME"                       => home.to_s,
      "CLAUDE_PERSONA_CONFIG_DIR"  => config.to_s,
      "CLAUDE_USER_CONFIG_PATH"    => (root / "user-claude.json").to_s,
      "CLAUDE_PROJECT_CONFIG_PATH" => (root / "project-claude.json").to_s,
    }
  end

  def run(args : Array(String))
    run_binary(args, extra_env: env)
  end
end

def with_name_folders(&)
  folders = NameFolders.new(Path[Dir.tempdir] / "claude-persona-names-#{Random.rand(1_000_000)}")
  [folders.personas / "team", folders.mcp / "team", folders.home, folders.elsewhere].each do |dir|
    Dir.mkdir_p(dir)
  end

  begin
    yield folders
  ensure
    FileUtils.rm_rf(folders.root.to_s)
  end
end

# A persona both migrations apply to.
def old_persona(marker : String) : String
  %(model = "sonnet"\ndescription = "#{marker}"\nversion = "0.0.1"\n\n[prompt]\nsystem = """\n#{marker}\n"""\n)
end

def current_persona(marker : String) : String
  %(model = "sonnet"\ndescription = "#{marker}"\nversion = "#{ClaudePersona::VERSION}"\n\n[prompt]\nsystem = "#{marker}"\n)
end

# The shapes of name that work, besides a leading slash or ~
WORKING_NAMES = {
  "a plain name"                  => "plain",
  "a name with dots"              => "setup.v2",
  "a name with two dots together" => "v..2",
  "a name with a space"           => "my dev",
  "a persona in a subfolder"      => "team/dev",
  "a linked persona"              => "linked",
  "a link with another file name" => "alias",
  "a persona in a linked folder"  => "shelf/deep",
}

# Writes the persona a working name stands for, described by that name.
def seed_working_persona(folders : NameFolders, name : String) : Path
  path = folders.personas / "#{name}.toml"
  case name
  when "linked", "alias"
    target = folders.elsewhere / (name == "alias" ? "original.toml" : "linked.toml")
    File.write(target, current_persona(name))
    File.symlink(target.to_s, path.to_s)
  when "shelf/deep"
    Dir.mkdir_p(folders.elsewhere / "shelf")
    File.symlink((folders.elsewhere / "shelf").to_s, (folders.personas / "shelf").to_s)
    File.write(path, current_persona(name))
  else
    File.write(path, current_persona(name))
  end
  path
end

def expect_refused(result, kind : String, name : String)
  result[:error].should eq("Error: #{kind} name '#{name}' can't contain '..'\n")
  result[:output].should eq("")
  result[:status].should eq(1)
end

def expect_untouched(path : Path, content : String)
  File.read(path).should eq(content)
  File.exists?("#{path}.bak").should be_false
end

# Restore the copied fixtures between examples. A command that rewrites a
# persona would otherwise leave it rewritten for every example after it.
Spec.before_each do
  seed_spec_config_dir
end

Spec.after_suite do
  FileUtils.rm_rf(SPEC_CONFIG_DIR.to_s) if Dir.exists?(SPEC_CONFIG_DIR)
end
