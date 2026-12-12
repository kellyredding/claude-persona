require "../spec_helper"

describe ClaudePersona::Error do
  it "is the base every anticipated failure descends from" do
    # The point of the base class: CLI.guard rescues it alone and still
    # covers each specific failure below it.
    ClaudePersona::PersonaNotFound
      .new("missing", Path["/tmp/missing.toml"])
      .should be_a(ClaudePersona::Error)

    ClaudePersona::McpConfigNotFound
      .new("missing", Path["/tmp/missing.json"])
      .should be_a(ClaudePersona::Error)

    ClaudePersona::InvalidEnvValue
      .new("worker", "KEY", "1")
      .should be_a(ClaudePersona::Error)

    ClaudePersona::InvalidEnvTable
      .new("worker", %("sonnet"))
      .should be_a(ClaudePersona::Error)
  end

  it "builds its own message from the values it was given" do
    error = ClaudePersona::PersonaNotFound.new("rails-dev", Path["/tmp/x.toml"])

    error.message.should eq("Persona 'rails-dev' not found at /tmp/x.toml")
  end

  it "says env must be a table, naming the persona when it has one" do
    ClaudePersona::InvalidEnvTable.new("worker", %("sonnet")).message
      .should eq(%(Persona 'worker' sets env to "sonnet", but env must be a table))
    ClaudePersona::InvalidEnvTable.new(nil, %(["a"])).message
      .should eq(%(A persona sets env to ["a"], but env must be a table))
  end
end
