defmodule Image.UntrustedLoadersTest do
  use ExUnit.Case, async: true

  # What the README says about libvips' untrusted loaders. Blocking them is
  # global to the BEAM, so each case runs in a BEAM of its own.

  @svg "<svg xmlns='http://www.w3.org/2000/svg' width='3' height='3'/>"

  test "the :image application does not set VIPS_BLOCK_UNTRUSTED or block SVG" do
    output =
      run("""
      Application.ensure_all_started(:image)
      IO.puts("env=\#{inspect(System.get_env("VIPS_BLOCK_UNTRUSTED"))}")
      IO.puts("svg=\#{elem(Image.from_svg("#{@svg}"), 0)}")
      """)

    assert output =~ "env=nil"
    assert output =~ "svg=ok"
  end

  test "Vix.Vips.block_untrusted_set/1 blocks SVG at runtime" do
    output =
      run("""
      Application.ensure_all_started(:image)
      :ok = Vix.Vips.block_untrusted_set(true)
      IO.puts("svg=\#{elem(Image.from_svg("#{@svg}"), 0)}")
      IO.puts("jpeg=\#{elem(Image.open("./test/support/images/Kip_small.jpg"), 0)}")
      """)

    assert output =~ "svg=error"
    assert output =~ "jpeg=ok"
  end

  defp run(script) do
    paths = Enum.flat_map(:code.get_path(), &["-pa", to_string(&1)])
    elixir = System.find_executable("elixir")

    {output, 0} =
      System.cmd(elixir, paths ++ ["-e", script],
        env: [{"VIPS_BLOCK_UNTRUSTED", nil}],
        stderr_to_stdout: true
      )

    output
  end
end
