require "../spec_helper"

describe "claude-persona inside a shell read loop" do
  it "leaves the loop's stdin pipe readable" do
    result = run_in_read_loop(["--version"])

    result[:output].should eq("got one\ngot two\ngot three\n")
    result[:error].should_not contain("read error")
  end
end
