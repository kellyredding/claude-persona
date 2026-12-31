require "toml"
require "json"

module ClaudePersona
  struct PersonaConfig
    getter version : String? # nil means pre-versioning (treat as "0.0.0")
    getter description : String
    getter model : String
    getter effort : String? # nil leaves the level to Claude Code
    getter directories : DirectoriesConfig?
    getter mcp : McpConfig?
    getter tools : ToolsConfig?
    getter permissions : PermissionsConfig?
    getter env : Hash(String, String) # empty when the persona sets none
    getter prompt : PromptConfig?

    def initialize(table : TOML::Table, name : String? = nil)
      @version = table["version"]?.try(&.as_s)
      @description = table["description"]?.try(&.as_s) || ""
      @model = table["model"]?.try(&.as_s) || "sonnet"
      @effort = table["effort"]?.try(&.as_s).try { |e| e.empty? ? nil : e }

      if dirs_table = table["directories"]?.try(&.as_h)
        @directories = DirectoriesConfig.new(dirs_table)
      end

      if mcp_table = table["mcp"]?.try(&.as_h)
        @mcp = McpConfig.new(mcp_table)
      end

      if tools_table = table["tools"]?.try(&.as_h)
        @tools = ToolsConfig.new(tools_table)
      end

      if perms_table = table["permissions"]?.try(&.as_h)
        @permissions = PermissionsConfig.new(perms_table)
      end

      @env = {} of String => String
      table["env"]?.try do |env|
        env_table = env.as_h? || raise InvalidEnvTable.new(name, env.inspect)
        env_table.each do |key, value|
          @env[key] = value.as_s? || raise InvalidEnvValue.new(name, key, value.to_s)
        end
      end

      if prompt_table = table["prompt"]?.try(&.as_h)
        @prompt = PromptConfig.new(prompt_table)
      end
    end

    def self.load(name : String) : PersonaConfig
      ClaudePersona.check_name("Persona", name)
      path = PERSONAS_DIR / "#{name}.toml"
      unless File.exists?(path)
        raise PersonaNotFound.new(name, path)
      end
      from_toml(File.read(path), name)
    end

    def self.from_toml(content : String, name : String? = nil) : PersonaConfig
      table = TOML.parse(content)
      new(table, name)
    end
  end

  struct DirectoriesConfig
    getter allowed : Array(String)

    def initialize(table : TOML::Table)
      @allowed = table["allowed"]?.try(&.as_a.map(&.as_s)) || [] of String
    end
  end

  struct McpConfig
    getter configs : Array(String)

    def initialize(table : TOML::Table)
      @configs = table["configs"]?.try(&.as_a.map(&.as_s)) || [] of String
    end
  end

  struct ToolsConfig
    getter allowed : Array(String)
    getter disallowed : Array(String)

    def initialize(table : TOML::Table)
      @allowed = table["allowed"]?.try(&.as_a.map(&.as_s)) || [] of String
      @disallowed = table["disallowed"]?.try(&.as_a.map(&.as_s)) || [] of String
    end
  end

  struct PermissionsConfig
    getter mode : String

    def initialize(table : TOML::Table)
      @mode = table["mode"]?.try(&.as_s) || "default"
    end
  end

  struct PromptConfig
    getter system : String
    getter initial_message : String

    def initialize(table : TOML::Table)
      @system = table["system"]?.try(&.as_s) || ""
      @initial_message = table["initial_message"]?.try(&.as_s) || ""
    end
  end
end
