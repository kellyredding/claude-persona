require "../spec_helper"

describe "show integration" do
  describe "a persona name stays inside the personas folder" do
    {"show" => [] of String, "show --json" => ["--json"]}.each do |command, flags|
      it "#{command} refuses '..'" do
        with_name_folders do |folders|
          beside = folders.config / "beside.toml"
          File.write(beside, old_persona("beside-marker"))

          {"../beside", "team/../../beside", "../missing"}.each do |name|
            expect_refused(folders.run(["show", name] + flags), "Persona", name)
          end
          expect_untouched(beside, old_persona("beside-marker"))
        end
      end
    end

    WORKING_NAMES.each do |label, name|
      it "shows #{label}" do
        with_name_folders do |folders|
          seed_working_persona(folders, name)

          folders.run(["show", name])[:output].should eq(current_persona(name))

          report = JSON.parse(folders.run(["show", name, "--json"])[:output])
          report["description"].should eq(name)
        end
      end
    end
  end

  describe "--json" do
    it "reports a persona's opening message" do
      result = run_binary(["show", "test-with-initial-message", "--json"])

      result[:status].should eq(0)
      report = JSON.parse(result[:output])
      report["name"].should eq("test-with-initial-message")
      report["initial_message"].should eq("Start your task now.")
      report["system_prompt"].should eq("You are a test assistant.")
      report["permission_mode"].should eq("default")
    end

    it "reports null for a persona with no opening message or prompt" do
      report = JSON.parse(run_binary(["show", "test-basic", "--json"])[:output])

      report["initial_message"].raw.should be_nil
      report["system_prompt"].raw.should be_nil
      report["effort"].raw.should be_nil
    end

    it "reports lists as arrays, empty when the persona sets none" do
      report = JSON.parse(run_binary(["show", "test-basic", "--json"])[:output])

      report["directories"].as_a.should be_empty
      report["mcp_configs"].as_a.should be_empty
      report["tools"]["allowed"].as_a.should be_empty
      report["tools"]["disallowed"].as_a.should be_empty
      report["env"].as_h.should be_empty
    end

    it "reports a persona's env as an object" do
      report = JSON.parse(run_binary(["show", "test-env", "--json"])[:output])

      report["env"]["CLAUDE_CODE_SUBAGENT_MODEL"].should eq("sonnet")
      report["env"]["PERSONA_ONLY"].should eq("kept")
    end

    it "errors naming the persona and key for a non-string env value" do
      with_temp_config_dir do |dir|
        File.write(dir / "personas" / "bad-env.toml", %(model = "sonnet"\n\n[env]\nMAX_THINKING_TOKENS = 1024\n))

        result = run_with_temp_config(dir, ["show", "bad-env", "--json"])

        result[:status].should eq(1)
        result[:error].should contain("Persona 'bad-env' sets env MAX_THINKING_TOKENS to 1024")
      end
    end

    it "errors in one line, naming the persona, for an env that is not a table" do
      with_temp_config_dir do |dir|
        File.write(dir / "personas" / "bad-env.toml", %(model = "sonnet"\nenv = "sonnet"\n))

        result = run_with_temp_config(dir, ["show", "bad-env", "--json"])

        result[:status].should eq(1)
        result[:error].should eq(%(Error: Persona 'bad-env' sets env to "sonnet", but env must be a table\n))
      end
    end

    it "still prints the raw TOML without --json" do
      output = run_binary(["show", "test-basic"])[:output]

      output.should contain(%(description = "Basic test persona"))
    end

    it "errors for an unknown persona" do
      result = run_binary(["show", "no-such-persona", "--json"])

      result[:status].should eq(1)
      result[:error].should contain("Persona 'no-such-persona' not found")
    end
  end
end
