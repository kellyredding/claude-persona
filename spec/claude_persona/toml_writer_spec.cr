require "../spec_helper"

describe ClaudePersona::TomlWriter do
  describe ".to_toml" do
    it "serializes minimal config with version after model" do
      toml_in = <<-TOML
      model = "sonnet"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      # Version should come after model (uses current VERSION when nil)
      result.should contain("model = \"sonnet\"")
      result.should contain("version = \"#{ClaudePersona::VERSION}\"")
      model_pos = result.index("model =").not_nil!
      version_pos = result.index("version =").not_nil!
      model_pos.should be < version_pos
    end

    it "preserves existing version" do
      toml_in = <<-TOML
      version = "0.1.0"
      model = "sonnet"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      result.should contain("version = \"0.1.0\"")
    end

    it "allows version override" do
      toml_in = <<-TOML
      version = "0.1.0"
      model = "sonnet"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config, "0.2.0")

      result.should contain("version = \"0.2.0\"")
      result.should_not contain("version = \"0.1.0\"")
    end

    it "writes effort between model and version when set" do
      toml_in = <<-TOML
      model = "opus"
      effort = "high"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      result.should contain("effort = \"high\"")
      effort_pos = result.index("effort =").not_nil!
      result.index("model =").not_nil!.should be < effort_pos
      effort_pos.should be < result.index("version =").not_nil!

      ClaudePersona::PersonaConfig.from_toml(result).effort.should eq("high")
    end

    it "omits effort when the persona does not set one" do
      toml_in = <<-TOML
      model = "opus"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      result.should_not contain("effort")
    end

    it "serializes full config with all sections in order" do
      toml_in = <<-TOML
      version = "0.1.1"
      description = "Test persona"
      model = "opus"

      [directories]
      allowed = ["~/projects"]

      [mcp]
      configs = ["context7"]

      [tools]
      allowed = ["Read", "Write"]
      disallowed = ["Bash(rm:*)"]

      [permissions]
      mode = "acceptEdits"

      [prompt]
      system = "You are helpful."
      initial_message = "Hello"

      [env]
      FOO = "bar"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      # Verify field order by checking positions
      # Order: description, model, version, then sections
      desc_pos = result.index("description =").not_nil!
      model_pos = result.index("model =").not_nil!
      version_pos = result.index("version =").not_nil!
      dirs_pos = result.index("[directories]").not_nil!
      mcp_pos = result.index("[mcp]").not_nil!
      tools_pos = result.index("[tools]").not_nil!
      perms_pos = result.index("[permissions]").not_nil!
      env_pos = result.index("[env]").not_nil!
      prompt_pos = result.index("[prompt]").not_nil!

      desc_pos.should be < model_pos
      model_pos.should be < version_pos
      version_pos.should be < dirs_pos
      dirs_pos.should be < mcp_pos
      mcp_pos.should be < tools_pos
      tools_pos.should be < perms_pos
      perms_pos.should be < env_pos
      env_pos.should be < prompt_pos
    end

    describe "env" do
      it "writes the keys in alphabetical order and reads them back" do
        toml_in = <<-TOML
        model = "sonnet"

        [env]
        ZED = "last"
        CLAUDE_CODE_SUBAGENT_MODEL = "sonnet"
        QUOTED = "say \\"hi\\""
        TOML

        result = ClaudePersona::TomlWriter.to_toml(ClaudePersona::PersonaConfig.from_toml(toml_in))

        result.should contain(
          "[env]\nCLAUDE_CODE_SUBAGENT_MODEL = \"sonnet\"\nQUOTED = \"say \\\"hi\\\"\"\nZED = \"last\"\n"
        )
        ClaudePersona::PersonaConfig.from_toml(result).env.should eq({
          "CLAUDE_CODE_SUBAGENT_MODEL" => "sonnet",
          "QUOTED"                     => %(say "hi"),
          "ZED"                        => "last",
        })
      end

      it "quotes a key that is not a bare TOML key" do
        toml_in = <<-TOML
        model = "sonnet"

        [env]
        "odd.key" = "value"
        TOML

        result = ClaudePersona::TomlWriter.to_toml(ClaudePersona::PersonaConfig.from_toml(toml_in))

        result.should contain(%("odd.key" = "value"))
        ClaudePersona::PersonaConfig.from_toml(result).env.should eq({"odd.key" => "value"})
      end

      it "writes a value and description holding a newline, tab, quote and backslash as TOML that parses back" do
        value = %(line one\nline two\t"quoted" back\\slash)
        config = ClaudePersona::PersonaConfig.new({
          "description" => TOML::Any.new(value),
          "model"       => TOML::Any.new("sonnet"),
          "env"         => TOML::Any.new({"MULTI" => TOML::Any.new(value)}),
        })

        result = ClaudePersona::TomlWriter.to_toml(config)

        result.should contain(%(MULTI = "line one\\nline two\\t\\"quoted\\" back\\\\slash"\n))
        parsed = ClaudePersona::PersonaConfig.from_toml(result)
        parsed.description.should eq(value)
        parsed.env.should eq({"MULTI" => value})
      end

      it "escapes every other control character, in a key as well as a value" do
        value = "cr\r bs\b ff\f soh\u0001ab del\u007F"
        config = ClaudePersona::PersonaConfig.new({
          "model" => TOML::Any.new("sonnet"),
          "env"   => TOML::Any.new({"odd\nkey" => TOML::Any.new(value)}),
        })

        result = ClaudePersona::TomlWriter.to_toml(config)

        result.should contain(%("odd\\nkey" = "cr\\r bs\\b ff\\f soh\\u0001\\u0061\\u0062 del\\u007F"\n))
        ClaudePersona::PersonaConfig.from_toml(result).env.should eq({"odd\nkey" => value})
      end

      it "omits the table when the persona sets no env" do
        result = ClaudePersona::TomlWriter.to_toml(ClaudePersona::PersonaConfig.from_toml(%(model = "sonnet")))

        result.should_not contain("[env]")
      end
    end

    it "handles multiline system prompts with literal strings" do
      toml_in = <<-TOML
      model = "sonnet"

      [prompt]
      system = '''
      Line one.
      Line two.
      '''
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      # Should use literal strings (''') to avoid toml.cr bug with embedded quotes
      result.should contain("system = '''")
      result.should contain("Line one.")
      result.should contain("Line two.")
    end

    describe "multi-line prompts across rewrites" do
      # TOML keeps the line break before a closing ''' as part of the value, so
      # where the closing quotes sit sets how many line breaks the value ends in.
      [{"no trailing line break", "Line one.\nLine two.'''"},
       {"one trailing line break", "Line one.\nLine two.\n'''"},
       {"several trailing line breaks", "Line one.\nLine two.\n\n\n\n'''"}].each do |label, body|
        it "writes the same bytes after a parse for a prompt with #{label}" do
          toml_in = "model = \"sonnet\"\n\n[prompt]\nsystem = '''\n#{body}\ninitial_message = '''\n#{body}\n"

          first = ClaudePersona::TomlWriter.to_toml(ClaudePersona::PersonaConfig.from_toml(toml_in))
          second = ClaudePersona::TomlWriter.to_toml(ClaudePersona::PersonaConfig.from_toml(first))

          second.should eq(first)
          first.should contain("system = '''\nLine one.\nLine two.\n'''\n")
          first.should contain("initial_message = '''\nLine one.\nLine two.\n'''\n")
        end
      end

      it "trims blank lines already before the closing quotes, then stays stable" do
        toml_in = "model = \"sonnet\"\n\n[prompt]\nsystem = '''\nLine one.\n\n\n\n'''\n" \
                  "initial_message = '''\nHello.\n\n'''\n"

        once = ClaudePersona::TomlWriter.to_toml(ClaudePersona::PersonaConfig.from_toml(toml_in))
        twice = ClaudePersona::TomlWriter.to_toml(ClaudePersona::PersonaConfig.from_toml(once))

        once.should contain("system = '''\nLine one.\n'''\n")
        once.should contain("initial_message = '''\nHello.\n'''\n")
        twice.should eq(once)
      end

      it "keeps a prompt ending in a quote mark readable" do
        toml_in = "model = \"sonnet\"\n\n[prompt]\nsystem = '''\nSay 'hi'\n'''\n"

        result = ClaudePersona::TomlWriter.to_toml(ClaudePersona::PersonaConfig.from_toml(toml_in))

        ClaudePersona::PersonaConfig.from_toml(result).prompt.not_nil!.system.should eq("Say 'hi'\n")
      end
    end

    it "round-trips a config without data loss" do
      toml_in = <<-TOML
      version = "0.1.1"
      description = "Test"
      model = "opus"

      [directories]
      allowed = ["~/projects", "~/docs"]

      [tools]
      allowed = ["Read"]

      [prompt]
      system = "Be helpful."
      TOML

      config1 = ClaudePersona::PersonaConfig.from_toml(toml_in)
      toml_out = ClaudePersona::TomlWriter.to_toml(config1)
      config2 = ClaudePersona::PersonaConfig.from_toml(toml_out)

      config2.version.should eq(config1.version)
      config2.description.should eq(config1.description)
      config2.model.should eq(config1.model)
      config2.directories.not_nil!.allowed.should eq(config1.directories.not_nil!.allowed)
      config2.tools.not_nil!.allowed.should eq(config1.tools.not_nil!.allowed)
      config2.prompt.not_nil!.system.should eq(config1.prompt.not_nil!.system)
    end

    it "escapes quotes in strings" do
      toml_in = <<-TOML
      description = "Test with \\"quotes\\""
      model = "sonnet"
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      result.should contain("description = \"Test with \\\"quotes\\\"\"")
    end

    it "handles multiline initial_message with literal strings" do
      toml_in = <<-TOML
      model = "sonnet"

      [prompt]
      initial_message = '''
      Line one.
      Line two.
      '''
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      # Should use literal strings (''') to avoid toml.cr bug with embedded quotes
      result.should contain("initial_message = '''")
      result.should contain("Line one.")
      result.should contain("Line two.")

      # Verify it round-trips correctly
      config2 = ClaudePersona::PersonaConfig.from_toml(result)
      config2.prompt.not_nil!.initial_message.should contain("Line one.")
      config2.prompt.not_nil!.initial_message.should contain("Line two.")
    end

    # Regression test for toml.cr bug with embedded quotes in multi-line basic strings
    # See: https://github.com/crystal-community/toml.cr - embedded quotes inside """
    # cause character corruption during round-trip parsing
    it "preserves embedded quotes in multiline prompts (regression)" do
      # This content has embedded quotes that trigger the toml.cr bug when using """
      toml_in = <<-TOML
      model = "sonnet"

      [prompt]
      system = '''
      Run this command:
      - mcp__server__call(assignee: "me", team: "FLEX", state: "In Progress")
      - Use date format: date +"%Y-%m-%d"
      '''
      TOML

      config = ClaudePersona::PersonaConfig.from_toml(toml_in)
      result = ClaudePersona::TomlWriter.to_toml(config)

      # Round-trip should preserve all content exactly
      config2 = ClaudePersona::PersonaConfig.from_toml(result)
      system = config2.prompt.not_nil!.system

      # These would fail if using """ due to toml.cr bug
      system.should contain(%(assignee: "me"))
      system.should contain(%(team: "FLEX"))
      system.should contain(%(state: "In Progress"))
      system.should contain(%(date +"%Y-%m-%d"))
    end
  end
end
