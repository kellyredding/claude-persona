require "../spec_helper"

# bin/release and bin/release-add in a checkout of their own, built by a made-up
# account with a made-up list. The programs that build and publish are
# stand-ins and origin is a folder, so nothing here can reach GitHub.
class ReleaseSandbox
  PROJECT = Path[__DIR__].parent.parent
  ACCOUNT = "zebrafish"
  ARCHIVE = "claude-persona-9.9.9-darwin.tar.gz"
  LINUX   = "claude-persona-9.9.9-linux-amd64.tar.gz"
  PROGRAM = <<-C
    #include <stdio.h>
    #include <string.h>
    const char *volatile held = HELD;
    int main(int argc, char **argv) {
      if (argc > 1 && strcmp(argv[1], "version") == 0) puts("9.9.9");
      else puts(__FILE__);
      return 0;
    }
    C
  STAND_INS = {
    "fakes/make" => <<-SH,
      [ "$1" != build ] || { mkdir -p build && cp "$SPEC_PROGRAM" build/claude-persona; }
      [ -z "${SPEC_LOSES:-}" ] || rm -f "${SPEC_LOSES:?}"
      SH
    "fakes/gh" => <<-SH,
      [ "$1 $2" != "release view" ] || [ -z "${SPEC_UNRELEASED:-}" ] || exit 1
      for file; do case "$file" in *.tar.gz*) cp "$file" "$SPEC_UPLOADED/" ;; esac; done
      SH
    # The check unpacks what it reads with this, so it knows which file that was.
    "fakes/gzip" => <<-SH,
      for file; do [ ! -f "$file" ] || /usr/bin/shasum -a 256 <"$file" >>"$SPEC_CHECKED"; done
      exec /usr/bin/gzip "$@"
      SH
    "linux/uname"   => %q|case "$1" in -m) echo x86_64 ;; *) echo Linux ;; esac|,
    "linux/shards"  => "",
    "linux/crystal" => %(mkdir -p build && cp "$SPEC_PROGRAM" build/claude-persona),
  }

  getter root : Path

  def initialize
    @root = Path[Dir.tempdir] / "claude-persona-release-#{Random.rand(1_000_000)}"
    make_home
    make_stand_ins
    make_checkout
  end

  def home : Path
    root / ACCOUNT
  end

  def repo : Path
    root / "repo"
  end

  def list : Path
    home / ".config" / "claude-persona" / "denylist.txt"
  end

  def program : Path
    home / "program"
  end

  def archive(name : String = ARCHIVE) : Path
    repo / "releases" / name
  end

  # What the stand-ins were asked for, a line each.
  def calls : String
    File.exists?(root / "calls") ? File.read(root / "calls") : ""
  end

  def put_list(*lines : String)
    File.write(list, lines.join('\n') + "\n")
  end

  # A universal program compiled in the account's home, so that the compiler
  # and the linker each write that folder into it. HELD is a C string's text.
  # ONLY is the one architecture to hold it, where not both do.
  def compile(held : String = "", only : String? = nil)
    File.write(home / "src" / "program.c", PROGRAM)
    flags = ["-arch", "arm64", "-arch", "x86_64", "-mmacosx-version-min=15.0"]
    object = (home / "program.o").to_s
    texts = {"arm64", "x86_64"}.flat_map do |arch|
      ["-Xarch_#{arch}", %(-DHELD="#{held if only.nil? || only == arch}")]
    end
    must("cc", ["-g", "-c", "-o", object, (home / "src" / "program.c").to_s] + texts + flags)
    must("cc", ["-o", program.to_s, object] + flags)
  end

  def release(extra = {} of String => String?)
    run("/bin/bash", ["bin/release", "--dry-run"], extra)
  end

  # A whole release, tag and upload too, of a version GitHub doesn't have. It
  # starts only once git and gh are known to be the sandbox's own.
  def publish
    here = File.realpath(root)
    {
      ["-c", "command -v gh"]                             => (root / "fakes" / "gh").to_s,
      ["-c", "cd \"$(git rev-parse --git-dir)\"; pwd -P"] => "#{here}/repo/.git",
      ["-c", "git remote get-url --push --all origin"]    => origin.to_s,
    }.each do |args, wanted|
      found = must("/bin/bash", args).strip
      raise "a release here could leave the sandbox: #{args.last}" unless found == wanted
    end
    run("/bin/bash", ["bin/release"], {"SPEC_UNRELEASED" => "1"} of String => String?)
  end

  # The tags in the checkout, then in its origin.
  def tags : Array(String)
    [repo, origin].map { |place| must("git", ["-C", place.to_s, "tag", "-l"]).strip }
  end

  def uploaded : Path
    root / "uploaded"
  end

  # The checksum of each archive the check read, in turn.
  def checked : Array(String)
    File.read_lines(root / "checked").map(&.split.first)
  end

  def origin : Path
    root / "origin.git"
  end

  def release_add
    run("/bin/bash", ["bin/release-add"], {"PATH" => "#{root / "linux"}:#{path}"} of String => String?)
  end

  def check(archive : Path)
    run("/bin/bash", ["bin/check-archive", archive.to_s])
  end

  # The file in an archive, unpacked.
  def unpack(name : String = ARCHIVE) : Path
    folder = root / "unpacked"
    Dir.mkdir_p(folder)
    must("/usr/bin/tar", ["-xzf", archive(name).to_s, "-C", folder.to_s])
    folder / name.rchop(".tar.gz")
  end

  def holds?(file : Path, text : String) : Bool
    run("/usr/bin/grep", ["-qaF", "--", text, file.to_s], {"LC_ALL" => "C"} of String => String?)[:status] == 0
  end

  def run(command : String, args : Array(String), extra = {} of String => String?) : NamedTuple(output: String, status: Int32)
    run_script(command, args, chdir: repo, env: env.merge(extra))
  end

  def must(command : String, args : Array(String)) : String
    result = run(command, args)
    raise "#{command} failed: #{result[:output]}" unless result[:status] == 0
    result[:output]
  end

  private def path : String
    "#{root / "fakes"}:#{ENV["PATH"]}"
  end

  private def env : Hash(String, String?)
    {
      "HOME"          => home.to_s,
      "RK_REAL_HOME"  => home.to_s,
      "PATH"          => path,
      "SPEC_CALLS"    => (root / "calls").to_s,
      "SPEC_CHECKED"  => (root / "checked").to_s,
      "SPEC_PROGRAM"  => program.to_s,
      "SPEC_UPLOADED" => uploaded.to_s,
      # Past the stand-in, gh would have no account and no host to ask.
      "GH_CONFIG_DIR" => (root / "gh").to_s,
      "GH_HOST"       => "github.invalid",
      "GH_TOKEN"      => nil,
      "GITHUB_TOKEN"  => nil,
      # And git can reach folders alone, none above the sandbox.
      "GIT_ALLOW_PROTOCOL"      => "file",
      "GIT_CEILING_DIRECTORIES" => root.to_s,
      "GIT_CONFIG_GLOBAL"       => "/dev/null",
      "GIT_CONFIG_NOSYSTEM"     => "1",
      "GIT_AUTHOR_NAME"         => "Example",
      "GIT_AUTHOR_EMAIL"        => "example@example.com",
      "GIT_COMMITTER_NAME"      => "Example",
      "GIT_COMMITTER_EMAIL"     => "example@example.com",
      "GIT_DIR"                 => nil,
      "GIT_WORK_TREE"           => nil,
      "GIT_INDEX_FILE"          => nil,
      "GIT_COMMON_DIR"          => nil,
      "GIT_OBJECT_DIRECTORY"    => nil,
      "GIT_CONFIG_COUNT"        => nil,
      "GIT_CONFIG_PARAMETERS"   => nil,
    } of String => String?
  end

  private def make_home
    Dir.mkdir_p(home / "src")
    Dir.mkdir_p(list.parent)
    put_list("# made up", ACCOUNT, "axolotl")
  end

  private def make_stand_ins
    STAND_INS.each do |name, body|
      file = root / name
      Dir.mkdir_p(file.parent)
      File.write(file, %(#!/bin/bash\necho "${0##*/} $*" >>"$SPEC_CALLS"\n#{body}\n))
      File.chmod(file, 0o755)
    end
  end

  private def make_checkout
    Dir.mkdir_p(repo / "spec" / "fixtures" / "personas")
    Dir.mkdir_p(repo / "release-notes")
    Dir.mkdir_p(uploaded)
    {"bin", "scripts"}.each do |folder|
      FileUtils.cp_r((PROJECT / folder).to_s, (repo / folder).to_s)
      Dir.each_child(repo / folder) { |name| File.chmod(repo / folder / name, 0o755) }
    end
    File.write(repo / ".gitignore", "/build/\n/releases/\n")
    File.write(repo / "VERSION.txt", "9.9.9\n")
    File.write(repo / "shard.yml", "version: 9.9.9\n")
    File.write(repo / "spec" / "fixtures" / "personas" / "one.toml", %(version = "9.9.9"\n))
    File.write(repo / "release-notes" / "v9.9.9.md", "- A made-up change\n")

    must("git", ["init", "-q", "--bare", origin.to_s])
    must("git", ["init", "-q", "-b", "main"])
    must("git", ["add", "-A"])
    must("git", ["commit", "-qm", "start"])
    must("git", ["remote", "add", "origin", origin.to_s])
    must("git", ["push", "-q", "origin", "main"])
  end
end

def with_release_sandbox(&)
  pending!("releases are built on an Apple Silicon Mac") unless {{ flag?(:darwin) && flag?(:aarch64) }}
  pending!("the check needs ripgrep") unless Process.find_executable("rg")

  sandbox = ReleaseSandbox.new
  begin
    yield sandbox
  ensure
    FileUtils.rm_rf(sandbox.root.to_s)
  end
end

describe "a release's download" do
  describe "bin/release" do
    it "ships the program without the folders it was built in" do
      with_release_sandbox do |sandbox|
        sandbox.compile
        sandbox.holds?(sandbox.program, "#{sandbox.home}/src/program.c").should be_true
        sandbox.holds?(sandbox.program, "#{sandbox.home}/program.o").should be_true
        # The linker's own entries, which name every source and object file.
        entries = ["-ap", "-arch", "all"]
        sandbox.must("nm", entries + [sandbox.program.to_s]).should match(/ O?SO /)

        result = sandbox.release

        result[:output].should contain("==> Dry run: stopping before the tag")
        result[:status].should eq(0)
        shipped = sandbox.unpack
        sandbox.holds?(shipped, ReleaseSandbox::ACCOUNT).should be_false
        sandbox.must("nm", entries + [shipped.to_s]).should_not match(/ O?SO /)
        folder = "/" + "_" * (sandbox.home.to_s.bytesize - 1)
        sandbox.must(shipped.to_s, [] of String).should eq("#{folder}/src/program.c\n")
        sandbox.must("codesign", ["--verify", "--strict", shipped.to_s])
      end
    end

    it "leaves the build itself as it was, for make install" do
      with_release_sandbox do |sandbox|
        sandbox.compile
        sandbox.release[:status].should eq(0)

        File.same_content?(sandbox.program, sandbox.repo / "build" / "claude-persona").should be_true
      end
    end

    it "packs the archive with root as its only owner" do
      with_release_sandbox do |sandbox|
        sandbox.compile
        sandbox.release[:status].should eq(0)

        archive = sandbox.archive.to_s
        sandbox.must("/usr/bin/tar", ["-tvzf", archive]).should match(/\A\S+\s+\d+\s+root\s+wheel\s[^\n]*\n\z/)
        sandbox.must("/usr/bin/tar", ["--numeric-owner", "-tvzf", archive]).should match(/\A\S+\s+\d+\s+0\s+0\s[^\n]*\n\z/)
      end
    end

    it "refuses a listed word in the program, without printing it" do
      with_release_sandbox do |sandbox|
        sandbox.compile(held: "built by axolotl")

        result = sandbox.release

        result[:status].should eq(1)
        result[:output].should contain("private word (line 3 of the list)")
        result[:output].should contain("so this run published nothing")
        result[:output].should_not contain("axolotl")
        result[:output].should_not contain("Dry run: stopping")
      end
    end

    it "tags and uploads nothing when it refuses the archive" do
      with_release_sandbox do |sandbox|
        sandbox.compile(held: "built by axolotl")

        result = sandbox.publish

        result[:status].should eq(1)
        result[:output].should contain("private word (line 3 of the list)")
        sandbox.tags.should eq(["", ""])
        sandbox.calls.should_not match(/^gh /m)
      end
    end

    it "uploads the very archive it checked, once it is clean" do
      with_release_sandbox do |sandbox|
        sandbox.compile

        result = sandbox.publish

        result[:output].should contain("==> Released v9.9.9")
        result[:status].should eq(0)
        sandbox.tags.should eq(["v9.9.9", "v9.9.9"])
        archive = ReleaseSandbox::ARCHIVE
        Dir.children(sandbox.uploaded).sort.should eq([archive, "#{archive}.sha256"])
        sent = sandbox.must("shasum", ["-a", "256", (sandbox.uploaded / archive).to_s]).split.first
        sandbox.checked.last.should eq(sent)
        File.read(sandbox.uploaded / "#{archive}.sha256").should eq("#{sent}  #{archive}\n")
      end
    end

    {"arm64", "x86_64"}.each do |arch|
      it "refuses another account's home folder that no list names, in #{arch} alone" do
        with_release_sandbox do |sandbox|
          # In two pieces, so that this file holds no such folder itself.
          sandbox.compile(held: "/Users/" + "quokka/lib/kit.c", only: arch)

          result = sandbox.release

          result[:status].should eq(1)
          result[:output].should contain("home folder")
          result[:output].should contain("so this run published nothing")
          result[:output].should_not contain("quokka")
        end
      end
    end

    it "refuses before the build when there is no list" do
      with_release_sandbox do |sandbox|
        File.delete(sandbox.list)

        result = sandbox.release

        result[:status].should eq(1)
        result[:output].should contain("there's no list of private words at ~/.config/claude-persona/denylist.txt")
        result[:output].should contain("so nothing was built")
        result[:output].should contain("The list is read from ~/.config/claude-persona/denylist.txt alone")
        sandbox.calls.should_not contain("make")
      end
    end

    it "refuses before the build when the list can't be read" do
      with_release_sandbox do |sandbox|
        File.delete(sandbox.list)
        File.symlink(sandbox.home / "gone.txt", sandbox.list)

        result = sandbox.release

        result[:status].should eq(1)
        result[:output].should contain("the list of private words, ~/.config/claude-persona/denylist.txt, can't be read")
        sandbox.calls.should_not contain("make")
      end
    end

    it "refuses before the build when the list has no word in it" do
      with_release_sandbox do |sandbox|
        sandbox.put_list("# nothing yet")

        result = sandbox.release

        result[:status].should eq(1)
        result[:output].should contain("has none in it")
        sandbox.calls.should_not contain("make")
      end
    end

    it "refuses before the build when the search can't run" do
      with_release_sandbox do |sandbox|
        File.write(sandbox.root / "fakes" / "rg", "#!/bin/bash\nexit 2\n")
        File.chmod(sandbox.root / "fakes" / "rg", 0o755)

        result = sandbox.release

        result[:status].should eq(1)
        result[:output].should contain("rg can't search here, so nothing is proved clean")
        sandbox.calls.should_not contain("make")
      end
    end

    it "refuses the archive when the list goes missing during the build" do
      with_release_sandbox do |sandbox|
        sandbox.compile

        result = sandbox.release({"SPEC_LOSES" => sandbox.list.to_s} of String => String?)

        result[:status].should eq(1)
        result[:output].should contain("there's no list of private words")
        result[:output].should contain("so this run published nothing")
        result[:output].should_not contain("Dry run: stopping")
      end
    end

    it "lets a short word through that only turns up by chance" do
      with_release_sandbox do |sandbox|
        # Between unprintable bytes, as a word nobody wrote stands in a program.
        sandbox.compile(held: "\\005\\006\\007\\005qok\\005\\006")
        sandbox.put_list(%q((?:^[\t\P{Cc}]{0,3}|[\t\P{Cc}]{4})\bqok\b))
        sandbox.release[:status].should eq(0)

        sandbox.put_list(%q(\bqok\b))
        sandbox.release[:output].should contain("private word (line 1 of the list)")
      end
    end

    it "still refuses that word where it was written" do
      with_release_sandbox do |sandbox|
        sandbox.compile(held: "built by qok here")
        sandbox.put_list(%q((?:^[\t\P{Cc}]{0,3}|[\t\P{Cc}]{4})\bqok\b))

        result = sandbox.release

        result[:status].should eq(1)
        result[:output].should contain("private word (line 1 of the list)")
      end
    end
  end

  describe "bin/check-archive" do
    it "refuses an owner or a group that is nobody's here, by its name or its number alone" do
      with_release_sandbox do |sandbox|
        root = {"--uid" => "0", "--gid" => "0", "--uname" => "root", "--gname" => "wheel"}
        archive = sandbox.root / "named.tar.gz"
        look = ->(owner : Hash(String, String)) do
          # Else what macOS records of a file's attributes would be a find too.
          plain = {"COPYFILE_DISABLE" => "1"} of String => String?
          options = ["--no-xattrs", "--no-fflags", "-czf", archive.to_s, "VERSION.txt"]
          sandbox.run("/usr/bin/tar", owner.to_a.flat_map(&.to_a) + options, plain)[:status].should eq(0)
          sandbox.check(archive)
        end
        look.call(root)[:status].should eq(0)

        {"--uid" => "64001", "--gid" => "64001", "--uname" => "quokka", "--gname" => "quokka"}.each do |option, value|
          result = look.call(root.merge({option => value}))

          result[:status].should eq(1)
          result[:output].should contain("an owner or a group other than root and wheel")
          result[:output].should_not contain(value)
        end
      end
    end
  end

  describe "bin/release-add" do
    it "uploads a build with neither the folders nor the owner it came from" do
      with_release_sandbox do |sandbox|
        File.write(sandbox.program, "#!/bin/sh\necho #{sandbox.home}/src\n")

        result = sandbox.release_add

        result[:output].should contain("==> Added claude-persona-9.9.9-linux-amd64")
        result[:status].should eq(0)
        sandbox.calls.should contain("gh release upload v9.9.9")
        sandbox.holds?(sandbox.unpack(ReleaseSandbox::LINUX), ReleaseSandbox::ACCOUNT).should be_false
        sandbox.check(sandbox.archive(ReleaseSandbox::LINUX))[:status].should eq(0)
      end
    end

    it "uploads nothing when the archive holds a listed word" do
      with_release_sandbox do |sandbox|
        File.write(sandbox.program, "#!/bin/sh\necho axolotl\n")

        result = sandbox.release_add

        result[:status].should eq(1)
        result[:output].should contain("private word (line 3 of the list)")
        result[:output].should_not contain("axolotl")
        sandbox.calls.should_not contain("gh release upload")
      end
    end

    it "refuses before the build when there is no list" do
      with_release_sandbox do |sandbox|
        File.delete(sandbox.list)

        result = sandbox.release_add

        result[:status].should eq(1)
        result[:output].should contain("so nothing was built")
        sandbox.calls.should_not contain("crystal")
      end
    end
  end
end
