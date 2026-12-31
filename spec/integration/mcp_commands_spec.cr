require "../spec_helper"

def claude_config(names : Array(String)) : String
  servers = names.to_h { |name| {name, {"type" => "http", "url" => "https://example.com/mcp"}} }
  {"mcpServers" => servers}.to_json
end

describe "an MCP config name stays inside the mcp folder" do
  {"show", "remove"}.each do |command|
    it "mcp #{command} refuses '..'" do
      with_name_folders do |folders|
        beside = folders.config / "beside.json"
        File.write(beside, %({"marker":"beside-marker"}))

        # stdin is closed, which remove takes as a yes
        {"../beside", "team/../../beside", "../missing"}.each do |name|
          expect_refused(folders.run(["mcp", command, name]), "MCP config", name)
        end
        expect_untouched(beside, %({"marker":"beside-marker"}))
      end
    end
  end

  it "mcp import refuses '..'" do
    with_name_folders do |folders|
      beside = folders.config / "beside.json"
      File.write(beside, %({"marker":"beside-marker"}))
      File.write(folders.root / "user-claude.json", claude_config(["../beside", "../fresh"]))
      File.write(folders.root / "project-claude.json", claude_config(["team/../../project"]))

      {"../beside", "../fresh", "team/../../project", "../missing"}.each do |name|
        expect_refused(folders.run(["mcp", "import", name]), "MCP config", name)
      end
      expect_untouched(beside, %({"marker":"beside-marker"}))
      File.exists?(folders.config / "fresh.json").should be_false
      File.exists?(folders.config / "project.json").should be_false
    end
  end

  it "mcp import-all skips each refused name, imports the rest and counts them" do
    with_name_folders do |folders|
      beside = folders.config / "beside.json"
      File.write(beside, %({"marker":"beside-marker"}))
      File.write(folders.root / "user-claude.json", claude_config(["first", "../beside", "last"]))
      File.write(folders.root / "project-claude.json", claude_config(["team/../../project"]))

      result = folders.run(["mcp", "import-all"])

      result[:error].should eq(
        "Error: MCP config name 'team/../../project' can't contain '..'\n" \
        "Error: MCP config name '../beside' can't contain '..'\n"
      )
      result[:output].should contain("Imported 2 MCP config(s).")
      result[:status].should eq(0)
      File.exists?(folders.mcp / "first.json").should be_true
      File.exists?(folders.mcp / "last.json").should be_true
      expect_untouched(beside, %({"marker":"beside-marker"}))
      File.exists?(folders.config / "project.json").should be_false
    end
  end

  it "imports, shows and removes names with dots or a subfolder" do
    with_name_folders do |folders|
      names = ["my.server", "v..2", "team/server"]
      File.write(folders.root / "user-claude.json", claude_config(names))

      names.each do |name|
        folders.run(["mcp", "import", name])[:status].should eq(0)
        folders.run(["mcp", "show", name])[:output].should contain("mcpServers")
        folders.run(["mcp", "remove", name])[:status].should eq(0)
        File.exists?(folders.mcp / "#{name}.json").should be_false
      end
    end
  end
end

describe "mcp available command" do
  it "lists user-scope MCPs with file path" do
    output = run_binary(["mcp", "available"])[:output]

    output.should contain("User scope")
    output.should contain("user-claude.json")
    output.should contain("user-mcp-http (http)")
    output.should contain("user-mcp-stdio (stdio)")
  end

  it "lists project-scope MCPs with file path" do
    output = run_binary(["mcp", "available"])[:output]

    output.should contain("Project scope")
    output.should contain("project-claude.json")
    output.should contain("project-mcp-sse (sse)")
  end

  it "shows both scopes always" do
    output = run_binary(["mcp", "available"])[:output]

    output.should contain("User scope")
    output.should contain("Project scope")
  end
end

describe "mcp list command" do
  it "lists imported MCP configs" do
    output = run_binary(["mcp", "list"])[:output]

    # test-mcp.json exists in fixtures
    output.should contain("test-mcp")
  end
end

describe "mcp show command" do
  it "displays imported MCP config JSON" do
    output = run_binary(["mcp", "show", "test-mcp"])[:output]

    output.should contain("mcpServers")
    output.should contain("test-mcp")
  end
end
