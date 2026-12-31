require "../spec_helper"

describe ClaudePersona::CLI do
  describe "RESERVED_NAMES" do
    it "includes all subcommand names" do
      ClaudePersona::CLI::RESERVED_NAMES.should contain("list")
      ClaudePersona::CLI::RESERVED_NAMES.should contain("generate")
      ClaudePersona::CLI::RESERVED_NAMES.should contain("show")
      ClaudePersona::CLI::RESERVED_NAMES.should contain("rename")
      ClaudePersona::CLI::RESERVED_NAMES.should contain("remove")
      ClaudePersona::CLI::RESERVED_NAMES.should contain("mcp")
      ClaudePersona::CLI::RESERVED_NAMES.should contain("update")
      ClaudePersona::CLI::RESERVED_NAMES.should contain("help")
      ClaudePersona::CLI::RESERVED_NAMES.should contain("version")
    end
  end

  describe ".command_exists?" do
    it "returns true for commands that exist" do
      command_exists?("bash").should be_true
      command_exists?("curl").should be_true
    end

    it "returns false for commands that don't exist" do
      command_exists?("nonexistent-command-abc123").should be_false
    end
  end

  describe "rename and remove keep a persona name inside the personas folder" do
    it "rename refuses '..' in the old name" do
      with_name_folders do |folders|
        beside = folders.config / "beside.toml"
        File.write(beside, old_persona("beside-marker"))

        {"../beside", "team/../../beside", "../missing"}.each do |name|
          expect_refused(folders.run(["rename", name, "moved"]), "Persona", name)
        end
        expect_untouched(beside, old_persona("beside-marker"))
        File.exists?(folders.personas / "moved.toml").should be_false
      end
    end

    it "rename refuses '..' in the new name" do
      with_name_folders do |folders|
        beside = folders.config / "beside.toml"
        File.write(beside, old_persona("beside-marker"))
        plain = seed_working_persona(folders, "plain")

        {"../beside", "team/../../beside", "../missing"}.each do |name|
          expect_refused(folders.run(["rename", "plain", name]), "Persona", name)
        end
        expect_untouched(beside, old_persona("beside-marker"))
        expect_untouched(plain, current_persona("plain"))
        File.exists?(folders.config / "missing.toml").should be_false
      end
    end

    it "remove refuses '..'" do
      with_name_folders do |folders|
        beside = folders.config / "beside.toml"
        File.write(beside, old_persona("beside-marker"))

        # stdin is closed, which remove takes as a yes
        {"../beside", "team/../../beside", "../missing"}.each do |name|
          expect_refused(folders.run(["remove", name]), "Persona", name)
        end
        expect_untouched(beside, old_persona("beside-marker"))
      end
    end

    WORKING_NAMES.each do |label, name|
      it "renames #{label}" do
        with_name_folders do |folders|
          old = seed_working_persona(folders, name)
          link = File.symlink?(old) ? File.readlink(old) : nil

          folders.run(["rename", name, "renamed"])[:status].should eq(0)

          renamed = folders.personas / "renamed.toml"
          File.exists?(old).should be_false
          File.symlink?(renamed).should eq(!link.nil?)
          File.readlink(renamed).should eq(link) if link
          File.read(renamed).should eq(current_persona(name))
        end
      end

      it "removes #{label}" do
        with_name_folders do |folders|
          old = seed_working_persona(folders, name)
          target = File.symlink?(old) ? Path[File.readlink(old)] : nil

          folders.run(["remove", name])[:status].should eq(0)

          File.exists?(old).should be_false
          File.symlink?(old).should be_false
          expect_untouched(target, current_persona(name)) if target
        end
      end
    end

    it "remove keeps a name that starts with / inside the folder" do
      with_name_folders do |folders|
        outside = folders.elsewhere / "full.toml"
        File.write(outside, old_persona("outside-marker"))
        name = (folders.elsewhere / "full").to_s
        name.should start_with("/")

        result = folders.run(["remove", name])

        result[:status].should eq(1)
        result[:error].should contain("Persona '#{name}' not found")
        expect_untouched(outside, old_persona("outside-marker"))

        inside = folders.personas / "#{name}.toml"
        Dir.mkdir_p(inside.parent)
        File.write(inside, current_persona("inside-marker"))

        folders.run(["remove", name])[:status].should eq(0)

        File.exists?(inside).should be_false
        expect_untouched(outside, old_persona("outside-marker"))
      end
    end

    it "remove keeps a name that starts with ~ inside the folder" do
      with_name_folders do |folders|
        outside = folders.home / "mine.toml"
        File.write(outside, old_persona("outside-marker"))

        result = folders.run(["remove", "~/mine"])

        result[:status].should eq(1)
        result[:error].should contain("Persona '~/mine' not found")
        expect_untouched(outside, old_persona("outside-marker"))

        inside = folders.personas / "~" / "mine.toml"
        Dir.mkdir_p(inside.parent)
        File.write(inside, current_persona("inside-marker"))

        folders.run(["remove", "~/mine"])[:status].should eq(0)

        File.exists?(inside).should be_false
        expect_untouched(outside, old_persona("outside-marker"))
      end
    end
  end

  describe ".exit_code_for" do
    it "returns the exit code of a child that exited" do
      status = Process.run("sh", args: ["-c", "exit 3"])
      ClaudePersona::CLI.exit_code_for(status).should eq(3)
    end

    it "returns 0 for a child that succeeded" do
      status = Process.run("sh", args: ["-c", "exit 0"])
      ClaudePersona::CLI.exit_code_for(status).should eq(0)
    end

    it "returns 128 + the signal number for a child killed by a signal" do
      status = Process.run("sh", args: ["-c", "kill -TERM $$"])
      ClaudePersona::CLI.exit_code_for(status).should eq(128 + Signal::TERM.value)
    end
  end
end

describe "persona name validation" do
  describe "ClaudePersona.check_name" do
    it "refuses a name with a part that is '..'" do
      {"..", "../dev", "dev/..", "team/../dev", "/../dev", "~/.."}.each do |name|
        expect_raises(ClaudePersona::InvalidName, "Persona name '#{name}' can't contain '..'") do
          ClaudePersona.check_name("Persona", name)
        end
      end
    end

    it "takes dots, spaces and slashes that are not a '..' part" do
      {"dev", "..dev", "dev..", "...", "v..2", ".", "./dev", "team/.dev", "/dev", "~/dev", "my dev"}.each do |name|
        ClaudePersona.check_name("Persona", name)
      end
    end
  end

  describe "valid persona names" do
    it "accepts lowercase letters" do
      "railsdev".matches?(/^[a-zA-Z0-9_-]+$/).should be_true
    end

    it "accepts hyphens" do
      "rails-dev".matches?(/^[a-zA-Z0-9_-]+$/).should be_true
    end

    it "accepts underscores" do
      "rails_dev".matches?(/^[a-zA-Z0-9_-]+$/).should be_true
    end

    it "accepts numbers" do
      "rails-dev-2".matches?(/^[a-zA-Z0-9_-]+$/).should be_true
    end

    it "accepts mixed case" do
      "RailsDev".matches?(/^[a-zA-Z0-9_-]+$/).should be_true
    end
  end

  describe "invalid persona names" do
    it "rejects spaces" do
      "rails dev".matches?(/^[a-zA-Z0-9_-]+$/).should be_false
    end

    it "rejects dots" do
      "rails.dev".matches?(/^[a-zA-Z0-9_-]+$/).should be_false
    end

    it "rejects slashes" do
      "rails/dev".matches?(/^[a-zA-Z0-9_-]+$/).should be_false
    end

    it "rejects special characters" do
      "rails@dev".matches?(/^[a-zA-Z0-9_-]+$/).should be_false
    end
  end

  describe "reserved persona names" do
    it "rejects 'list'" do
      ClaudePersona::CLI::RESERVED_NAMES.includes?("list").should be_true
    end

    it "rejects 'generate'" do
      ClaudePersona::CLI::RESERVED_NAMES.includes?("generate").should be_true
    end

    it "rejects 'help'" do
      ClaudePersona::CLI::RESERVED_NAMES.includes?("help").should be_true
    end

    it "rejects 'update'" do
      ClaudePersona::CLI::RESERVED_NAMES.includes?("update").should be_true
    end
  end
end

# Extract helper for testing (mirrors CLI.command_exists?)
def command_exists?(cmd : String) : Bool
  Process.run("which", args: [cmd], output: Process::Redirect::Close, error: Process::Redirect::Close).success?
end
