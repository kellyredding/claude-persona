module ClaudePersona
  class CommandBuilder
    getter args : Array(String)
    getter initial_message : String?

    def initialize(
      @config : PersonaConfig,
      session_id : String? = nil,
      resuming : Bool = false,
      vibe : Bool = false,
      initial_message : String? = nil,
      print_prompt : String? = nil,
      output_format : String? = nil,
      settings : String? = nil,
      overrides : LaunchOverrides = LaunchOverrides.new,
    )
      @session_id = session_id
      @resuming = resuming
      @vibe = vibe
      @print_prompt = print_prompt
      @output_format = output_format
      @settings = settings
      @overrides = overrides
      @args = [] of String

      # Use provided initial_message, or fall back to config's initial_message
      # Skip config's initial_message when resuming (session already started)
      @initial_message = initial_message || (resuming ? nil : @config.prompt.try(&.initial_message).try { |m| m.empty? ? nil : m })
    end

    def build : Array(String)
      add_session_id
      add_model
      add_effort
      add_system_prompt
      add_directories
      add_tools
      add_mcp_configs
      add_permission_mode
      add_vibe_mode
      add_overrides
      add_print_mode
      add_output_format
      add_settings
      add_initial_message

      @args
    end

    private def add_session_id
      if session_id = @session_id
        if @resuming
          @args << "--resume" << session_id
        else
          @args << "--session-id" << session_id
        end
      end
    end

    private def add_model
      @args << "--model" << @config.model
    end

    private def add_effort
      if effort = @config.effort
        @args << "--effort" << effort
      end
    end

    private def add_system_prompt
      if prompt = @config.prompt
        unless prompt.system.empty?
          @args << "--system-prompt" << prompt.system
        end
      end
    end

    private def add_directories
      if dirs = @config.directories
        dirs.allowed.each do |dir|
          expanded = Path[dir].expand(home: true).to_s
          @args << "--add-dir" << expanded
        end
      end
    end

    private def add_tools
      if tools = @config.tools
        unless tools.allowed.empty?
          @args << "--allowed-tools"
          @args.concat(tools.allowed)
        end

        unless tools.disallowed.empty?
          @args << "--disallowed-tools"
          @args.concat(tools.disallowed)
        end
      end
    end

    private def add_mcp_configs
      if mcp = @config.mcp
        unless mcp.configs.empty?
          @args << "--strict-mcp-config"

          paths = McpHandler.resolve_mcp_paths(mcp.configs)
          paths.each do |path|
            @args << "--mcp-config" << path
          end
        end
      end
    end

    private def add_permission_mode
      if perms = @config.permissions
        @args << "--permission-mode" << perms.mode
      end
    end

    private def add_vibe_mode
      if @vibe
        @args << "--dangerously-skip-permissions"
      end
    end

    private def add_overrides
      if mode = @overrides.permission_mode
        @args << "--permission-mode" << mode
      end

      unless @overrides.disallowed_tools.empty?
        @args << "--disallowed-tools"
        @args.concat(@overrides.disallowed_tools)
      end
    end

    private def add_print_mode
      if @print_prompt
        @args << "--print"
        # Disable session persistence for one-shot calls
        @args << "--no-session-persistence"
      end
    end

    private def add_output_format
      if fmt = @output_format
        @args << "--output-format" << fmt
      end
    end

    private def add_settings
      if settings = @settings
        @args << "--settings" << settings
      end
    end

    private def add_initial_message
      # Print prompt takes the positional arg slot, otherwise use initial_message
      msg = @print_prompt || @initial_message
      if msg
        @args << "--" << msg
      end
    end

    # Format command for dryrun output
    def format_command : String
      build if @args.empty?

      lines = ["# claude-persona v#{VERSION}", "claude \\"]

      # Group args into flag + value(s) for readable output
      i = 0
      while i < @args.size
        arg = @args[i]

        # Skip the -- separator and initial_message (handled separately)
        if arg == "--"
          break
        end

        if arg.starts_with?("--")
          # Collect all values until next flag or end of flags
          values = [] of String
          j = i + 1
          while j < @args.size && !@args[j].starts_with?("--")
            values << @args[j]
            j += 1
          end

          if values.empty?
            # Flag with no value (e.g., --dangerously-skip-permissions)
            lines << "  #{arg} \\"
          elsif values.size == 1
            # Single value - may need truncation or quoting
            value = values.first
            # Settings stay whole: the env and hooks they carry are what a dry run is read for
            display_value = if value.size > 60 && arg != "--settings"
                              "\"#{value[0, 57]}...\""
                            else
                              value.includes?(" ") || value.includes?("(") ? "\"#{value}\"" : value
                            end
            lines << "  #{arg} #{display_value} \\"
          else
            # Multiple values (e.g., --allowed-tools Read Write Edit)
            quoted_values = values.map do |v|
              v.includes?(" ") || v.includes?("(") ? "\"#{v}\"" : v
            end
            lines << "  #{arg} #{quoted_values.join(" ")} \\"
          end

          i = j
        else
          i += 1
        end
      end

      # Add positional arg with -- separator (print prompt or initial_message)
      if msg = (@print_prompt || @initial_message)
        display_msg = if msg.size > 60
                        "\"#{msg[0, 57]}...\""
                      else
                        "\"#{msg}\""
                      end
        lines << "  -- #{display_msg}"
      else
        # Remove trailing backslash from last line when no initial_message
        lines[-1] = lines[-1].rchop(" \\")
      end

      lines.join("\n")
    end
  end
end
