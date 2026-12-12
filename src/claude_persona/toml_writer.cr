module ClaudePersona
  module TomlWriter
    # Serialize PersonaConfig to TOML string with controlled field order
    def self.to_toml(config : PersonaConfig, version_override : String? = nil) : String
      lines = [] of String

      # Description (if present)
      unless config.description.empty?
        lines << "description = #{quote(config.description)}"
      end

      # Model
      lines << "model = #{quote(config.model)}"

      if effort = config.effort
        lines << "effort = #{quote(effort)}"
      end

      # Version (after description and model for readability)
      version = version_override || config.version || VERSION
      lines << "version = #{quote(version)}"

      # Directories section
      if dirs = config.directories
        unless dirs.allowed.empty?
          lines << ""
          lines << "[directories]"
          lines << "allowed = ["
          dirs.allowed.each { |d| lines << "  #{quote(d)}," }
          lines << "]"
        end
      end

      # MCP section
      if mcp = config.mcp
        unless mcp.configs.empty?
          lines << ""
          lines << "[mcp]"
          lines << "configs = [#{mcp.configs.map { |c| quote(c) }.join(", ")}]"
        end
      end

      # Tools section
      if tools = config.tools
        if !tools.allowed.empty? || !tools.disallowed.empty?
          lines << ""
          lines << "[tools]"
          unless tools.allowed.empty?
            lines << "allowed = [#{tools.allowed.map { |t| quote(t) }.join(", ")}]"
          end
          unless tools.disallowed.empty?
            lines << "disallowed = [#{tools.disallowed.map { |t| quote(t) }.join(", ")}]"
          end
        end
      end

      # Permissions section
      if perms = config.permissions
        lines << ""
        lines << "[permissions]"
        lines << "mode = #{quote(perms.mode)}"
      end

      # Env section
      unless config.env.empty?
        lines << ""
        lines << "[env]"
        config.env.keys.sort.each do |key|
          lines << "#{key_name(key)} = #{quote(config.env[key])}"
        end
      end

      # Prompt section
      if prompt = config.prompt
        if !prompt.system.empty? || !prompt.initial_message.empty?
          lines << ""
          lines << "[prompt]"
          unless prompt.system.empty?
            if prompt.system.includes?("\n")
              lines.concat(multiline("system", prompt.system))
            else
              lines << "system = #{quote(prompt.system)}"
            end
          end
          unless prompt.initial_message.empty?
            if prompt.initial_message.includes?("\n")
              lines.concat(multiline("initial_message", prompt.initial_message))
            else
              lines << "initial_message = #{quote(prompt.initial_message)}"
            end
          end
        end
      end

      lines.join("\n") + "\n"
    end

    # Write config to file path
    def self.write(path : Path, config : PersonaConfig, version_override : String? = nil)
      File.write(path, to_toml(config, version_override))
    end

    # Literal, since toml.cr misreads quotes in a basic string. The line break
    # before the closing ''' is part of the value, so trailing breaks are dropped
    # or each rewrite adds one; a prompt ending in ' needs the ''' on its own line.
    private def self.multiline(key : String, value : String) : Array(String)
      ["#{key} = '''", value.rstrip("\r\n"), "'''"]
    end

    private def self.key_name(key : String) : String
      key.matches?(/\A[A-Za-z_][A-Za-z0-9_-]*\z/) ? key : quote(key)
    end

    # A TOML basic string, which may hold no raw control character. MEASURED
    # (toml.cr 0.8.1): a hex digit right after \uXXXX is read as part of the
    # escape, so one there is escaped too.
    private def self.quote(s : String) : String
      String.build do |io|
        io << '"'
        after_unicode = false
        s.each_char do |char|
          unicode = false
          case char
          when '\\' then io << "\\\\"
          when '"'  then io << "\\\""
          when '\n' then io << "\\n"
          when '\t' then io << "\\t"
          when '\r' then io << "\\r"
          when '\b' then io << "\\b"
          when '\f' then io << "\\f"
          else
            if char.control? || (after_unicode && char.hex?)
              io << "\\u" << char.ord.to_s(16, upcase: true).rjust(4, '0')
              unicode = true
            else
              io << char
            end
          end
          after_unicode = unicode
        end
        io << '"'
      end
    end
  end
end
