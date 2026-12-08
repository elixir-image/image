# Pins each dependency in mix.exs to the lowest version its requirement
# allows, for the minimum-dependencies row of the CI workflow. A pin that no
# longer satisfies its requirement stops the run, so a floor raised in
# mix.exs cannot leave this row testing a version consumers can no longer
# get. Lower a floor in mix.exs only together with its pin here.
#
#   elixir .github/scripts/pin_minimum_dependencies.exs

floors = [
  vix: "0.44.1",
  color: "1.1.0",
  xav: "0.10.0",
  evision: "1.1.0",
  phoenix_html: "2.14.0",
  plug: "1.15.0",
  req: "0.5.11",
  kino: "0.13.0",
  nx: "0.12.1"
]

pin = fn {name, version}, source ->
  pattern = Regex.compile!(~s/\\{:#{name}, "([^"]*)"/)

  case Regex.run(pattern, source) do
    [_dependency, requirement] ->
      if Version.match?(version, requirement) do
        IO.puts("#{name}: #{requirement} -> == #{version}")
        Regex.replace(pattern, source, ~s/{:#{name}, "== #{version}"/, global: false)
      else
        IO.puts(:stderr, "#{name} #{version} does not satisfy #{inspect(requirement)} in mix.exs")
        System.halt(1)
      end

    nil ->
      IO.puts(:stderr, "#{name} is not a dependency in mix.exs")
      System.halt(1)
  end
end

pinned =
  floors
  |> Enum.reduce(File.read!("mix.exs"), pin)

File.write!("mix.exs", pinned)
