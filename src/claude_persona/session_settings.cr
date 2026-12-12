require "json"

module ClaudePersona
  module SessionSettings
    # Passed inline to `claude --settings` rather than as a file: claude-persona
    # replaces itself with claude, so nothing is left to delete a file after.
    #
    # Lowest to highest: the persona's env, a host's settings deep-merged over
    # it, then the session id, which nothing can override.
    def self.json(
      session_id : String,
      host : String? = nil,
      env : Hash(String, String) = {} of String => String,
    ) : String
      own = {"env" => JSON::Any.new({"CLAUDE_CLI_SESSION_ID" => JSON::Any.new(session_id)})}
      deep_merge(merged(host, env), own).to_json
    end

    # The same for a launch that carries no session id, or nil when neither the
    # persona nor a host has settings to pass.
    def self.without_session_json(
      host : String?,
      env : Hash(String, String) = {} of String => String,
    ) : String?
      return nil if host.nil? && env.empty?

      merged(host, env).to_json
    end

    private def self.merged(host : String?, env : Hash(String, String)) : Hash(String, JSON::Any)
      persona = {} of String => JSON::Any
      unless env.empty?
        persona["env"] = JSON::Any.new(env.transform_values { |value| JSON::Any.new(value) })
      end
      deep_merge(persona, parse(host))
    end

    private def self.parse(source : String?) : Hash(String, JSON::Any)
      return {} of String => JSON::Any unless source

      JSON.parse(source).as_h? || raise InvalidSettingsError.new("got #{source.strip[0, 40]}")
    rescue e : JSON::ParseException
      raise InvalidSettingsError.new(e.message || "invalid JSON")
    end

    private def self.deep_merge(
      base : Hash(String, JSON::Any),
      overlay : Hash(String, JSON::Any),
    ) : Hash(String, JSON::Any)
      result = base.dup
      overlay.each do |key, value|
        left = result[key]?.try(&.as_h?)
        right = value.as_h?
        result[key] = left && right ? JSON::Any.new(deep_merge(left, right)) : value
      end
      result
    end
  end
end
