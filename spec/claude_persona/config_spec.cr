require "../spec_helper"

describe ClaudePersona::PersonaConfig do
  describe ".load" do
    it "refuses a name with '..'" do
      File.write(SPEC_CONFIG_DIR / "beside.toml", current_persona("beside-marker"))

      {"../beside", "../missing"}.each do |name|
        expect_raises(ClaudePersona::InvalidName, "Persona name '#{name}' can't contain '..'") do
          ClaudePersona::PersonaConfig.load(name)
        end
      end
    end
  end

  describe ".from_toml" do
    it "parses minimal config with defaults" do
      toml = <<-TOML
      model = "sonnet"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.version.should be_nil
      config.description.should eq("") # default
      config.model.should eq("sonnet")
      config.effort.should be_nil
      config.directories.should be_nil
      config.mcp.should be_nil
      config.tools.should be_nil
      config.permissions.should be_nil
      config.env.should be_empty
      config.prompt.should be_nil
    end

    it "parses version field" do
      toml = <<-TOML
      version = "0.1.1"
      model = "sonnet"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.version.should eq("0.1.1")
    end

    it "defaults version to nil when missing" do
      toml = <<-TOML
      model = "sonnet"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.version.should be_nil
    end

    it "parses effort field" do
      toml = <<-TOML
      model = "opus"
      effort = "high"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.effort.should eq("high")
    end

    it "treats an empty effort as unset" do
      toml = <<-TOML
      model = "opus"
      effort = ""
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.effort.should be_nil
    end

    it "parses all config sections" do
      toml = <<-TOML
      description = "Full config"
      model = "opus"

      [directories]
      allowed = ["~/projects", "~/docs"]

      [mcp]
      configs = ["context7", "linear"]

      [tools]
      allowed = ["Read", "Write"]
      disallowed = ["Bash(rm:*)"]

      [permissions]
      mode = "acceptEdits"

      [prompt]
      system = "You are helpful."
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.description.should eq("Full config")
      config.model.should eq("opus")
      config.directories.not_nil!.allowed.should eq(["~/projects", "~/docs"])
      config.mcp.not_nil!.configs.should eq(["context7", "linear"])
      config.tools.not_nil!.allowed.should eq(["Read", "Write"])
      config.tools.not_nil!.disallowed.should eq(["Bash(rm:*)"])
      config.permissions.not_nil!.mode.should eq("acceptEdits")
      config.prompt.not_nil!.system.should eq("You are helpful.")
    end

    it "handles multiline system prompts" do
      toml = <<-TOML
      description = "Multiline test"

      [prompt]
      system = """
      Line one.
      Line two.
      Line three.
      """
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.prompt.not_nil!.system.should contain("Line one.")
      config.prompt.not_nil!.system.should contain("Line two.")
    end

    it "parses initial_message in prompt section" do
      toml = <<-TOML
      description = "Test"

      [prompt]
      system = "You are helpful."
      initial_message = "Start working on the task."
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.prompt.not_nil!.system.should eq("You are helpful.")
      config.prompt.not_nil!.initial_message.should eq("Start working on the task.")
    end

    it "defaults initial_message to empty string" do
      toml = <<-TOML
      description = "Test"

      [prompt]
      system = "You are helpful."
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.prompt.not_nil!.initial_message.should eq("")
    end

    it "parses the env table" do
      toml = <<-TOML
      model = "sonnet"

      [env]
      CLAUDE_CODE_SUBAGENT_MODEL = "sonnet"
      EMPTY = ""
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml)
      config.env.should eq({"CLAUDE_CODE_SUBAGENT_MODEL" => "sonnet", "EMPTY" => ""})
    end

    it "rejects a non-string env value, naming the persona and the key" do
      toml = <<-TOML
      model = "sonnet"

      [env]
      MAX_THINKING_TOKENS = 1024
      TOML

      expect_raises(
        ClaudePersona::InvalidEnvValue,
        "Persona 'worker' sets env MAX_THINKING_TOKENS to 1024, but env values must be quoted strings",
      ) do
        ClaudePersona::PersonaConfig.from_toml(toml, "worker")
      end
    end

    it "rejects a nested table under env" do
      toml = <<-TOML
      model = "sonnet"

      [env.NESTED]
      key = "value"
      TOML

      expect_raises(ClaudePersona::InvalidEnvValue, "sets env NESTED") do
        ClaudePersona::PersonaConfig.from_toml(toml, "worker")
      end
    end

    it "rejects an env that is a string rather than a table" do
      toml = <<-TOML
      model = "sonnet"
      env = "sonnet"
      TOML

      expect_raises(
        ClaudePersona::InvalidEnvTable,
        %(Persona 'worker' sets env to "sonnet", but env must be a table),
      ) do
        ClaudePersona::PersonaConfig.from_toml(toml, "worker")
      end
    end

    it "rejects an env that is an array rather than a table" do
      toml = <<-TOML
      model = "sonnet"
      env = ["a"]
      TOML

      expect_raises(
        ClaudePersona::InvalidEnvTable,
        %(Persona 'worker' sets env to ["a"], but env must be a table),
      ) do
        ClaudePersona::PersonaConfig.from_toml(toml, "worker")
      end
    end
  end
end
