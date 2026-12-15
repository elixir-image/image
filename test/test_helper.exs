paths = Path.wildcard("test/support/did_not_match/**/*.{png,tif,jpg,webp,gif}")
Enum.each(paths, &File.rm/1)

Application.ensure_all_started(:telemetry)

# Tests that compare rendered text with reference images need the same fonts
# on every machine: fontconfig, configured by test/support/fonts/fonts.conf to
# see only the fonts in test/support/fonts and priv/fonts. Both variables are
# read by C libraries when they initialise, which System.put_env/2 does not
# reach, so they must be set before the VM starts. CI sets them; elsewhere
# these tests are excluded unless they are set:
#
#   PANGOCAIRO_BACKEND=fc FONTCONFIG_FILE=$PWD/test/support/fonts/fonts.conf mix test
fonts_conf = Path.expand("support/fonts/fonts.conf", __DIR__)

text_excludes =
  if System.get_env("FONTCONFIG_FILE") == fonts_conf and
       System.get_env("PANGOCAIRO_BACKEND") == "fc" do
    []
  else
    IO.puts(
      "Excluding the text rendering tests: set PANGOCAIRO_BACKEND=fc and " <>
        "FONTCONFIG_FILE=#{fonts_conf} to include them."
    )

    [text: true, text_avatar: true]
  end

# Gain map tests need a libvips built with libuhdr (8.18 or later). The
# precompiled libvips shipped by `vix` has it; a platform-provided one may not.
gain_map_excludes =
  if Code.ensure_loaded?(Vix.Vips.Operation) and
       function_exported?(Vix.Vips.Operation, :uhdrload, 1) do
    []
  else
    [gain_map: true]
  end

# Tests of HEIC, JPEG XL and JPEG 2000 are tagged with the format and run
# only when the libvips in use can both decode and encode it. The
# precompiled libvips shipped by `vix` has none of them; a libvips built
# by scripts/build_libvips.sh has all three, and test/capability_test.exs
# fails if it does not, so on that build these tests cannot be skipped.
format_excludes =
  for format <- [:heic, :jxl, :jp2],
      not (Image.decodes?(format) and Image.encodes?(format)) do
    {format, true}
  end

if match?([_ | _], format_excludes) do
  IO.puts(
    "Excluding tests of formats this libvips cannot decode and encode: " <>
      inspect(Keyword.keys(format_excludes))
  )
end

# The S3 streaming tests need an S3-compatible endpoint (see
# guides/development.md), so they run only when asked for:
#
#   mix test --include s3
s3_excludes = [s3: true]

# Tests that need an optional dependency are tagged with it, and run only
# when it is loaded. CI runs the suite once more with the optional
# dependencies left out:
#
#   mix compile --no-optional-deps && mix test --no-compile --no-deps-check
optional_dependencies = [nx: Nx, video: Xav, kino: Kino, plug: Plug.Conn, s3: ExAws.S3]

optional_excludes =
  for {tag, module} <- optional_dependencies, not Code.ensure_loaded?(module) do
    {tag, true}
  end

if match?([_ | _], optional_excludes) do
  IO.puts(
    "Excluding tests that need an optional dependency that is not loaded: " <>
      inspect(Keyword.keys(optional_excludes))
  )
end

ExUnit.configure(
  exclude:
    text_excludes ++ gain_map_excludes ++ format_excludes ++ s3_excludes ++ optional_excludes,
  timeout: 120_000
)

ExUnit.start()
