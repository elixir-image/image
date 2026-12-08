defmodule Image.VipsProxyTest do
  @moduledoc """
  `Image.Vips.Image` and `Image.Vips.MutableImage` wrap libvips errors
  from `Vix.Vips.Image` and `Vix.Vips.MutableImage` in `Image.Error`,
  as `Image.Vips.Operation` does for `Vix.Vips.Operation`.

  """
  use ExUnit.Case, async: true

  @fallible_image ~w(build_image copy_memory get_pixel header_field_names header_value
    header_value_as_string mutate new_from_binary new_from_buffer new_from_enum
    new_from_file new_from_image new_from_list new_matrix_from_array new_temp_file to_list
    write_to_binary write_to_buffer write_to_file write_to_tensor)

  @fallible_mutable ~w(get remove set update)

  test "a libvips error from Vix.Vips.Image becomes an Image.Error" do
    assert {:error,
            %Image.Error{
              reason: "Failed to create image from memory",
              operation: :new_from_binary
            }} = Image.Vips.Image.new_from_binary(<<1, 2, 3>>, 10, 10, 3, :VIPS_FORMAT_UCHAR)
  end

  test "a successful call passes through unchanged" do
    image = Image.new!(2, 2, color: :red)

    assert Image.Vips.Image.write_to_binary(image) == Vix.Vips.Image.write_to_binary(image)
  end

  test "an Image.Error returned from a mutate/2 callback keeps its operation" do
    image = Image.new!(2, 2, color: :red)
    error = %Image.Error{reason: :invalid_option, operation: :mine, message: "mine"}

    assert {:error, ^error} = Image.Vips.Image.mutate(image, fn _mutable -> {:error, error} end)
  end

  test "a libvips error from Vix.Vips.MutableImage becomes an Image.Error" do
    image = Image.new!(2, 2, color: :red)

    assert {:error, %Image.Error{operation: :remove}} =
             Image.Vips.Image.mutate(image, fn mutable ->
               Image.Vips.MutableImage.remove(mutable, "no-such-field")
             end)
  end

  test "library code calls the fallible Vix image functions only through the proxies" do
    image_calls = Enum.join(@fallible_image, "|")
    mutable_calls = Enum.join(@fallible_mutable, "|")

    direct =
      ~r/(?<![\w.])(?:Vimage|Vix\.Vips\.Image)\.(?:#{image_calls})!?[(\/]|(?<![\w.])(?:MutableImage|Vix\.Vips\.MutableImage)\.(?:#{mutable_calls})[(\/]/

    offenders =
      for path <- Path.wildcard("lib/**/*.ex"),
          not String.starts_with?(path, "lib/image/vips/"),
          {line, number} <- path |> File.read!() |> String.split("\n") |> Enum.with_index(1),
          not String.contains?(line, ["iex>", "...>", "`"]),
          not String.starts_with?(String.trim_leading(line), "#"),
          Regex.match?(direct, line) do
        "#{path}:#{number}: #{String.trim(line)}"
      end

    assert offenders == [],
           "Call these through Image.Vips.Image or Image.Vips.MutableImage:\n" <>
             Enum.join(offenders, "\n")
  end

  test "library code calls libvips operations only through the proxies" do
    direct =
      ~r/alias Vix\.Vips\.(?:Mutable)?Operation\b|(?<![\w.])Vix\.Vips\.(?:Mutable)?Operation\.[a-z_]+[!?]?\(/

    offenders =
      for path <- Path.wildcard("lib/**/*.ex"),
          not String.starts_with?(path, "lib/image/vips/"),
          {line, number} <- path |> File.read!() |> code_lines() |> Enum.with_index(1),
          not String.starts_with?(String.trim_leading(line), "#"),
          Regex.match?(direct, line) do
        "#{path}:#{number}: #{String.trim(line)}"
      end

    assert offenders == [],
           "Call these through Image.Vips.Operation or Image.Vips.MutableOperation:\n" <>
             Enum.join(offenders, "\n")
  end

  # The source's lines with every heredoc (the docs, whose examples may
  # call Vix directly) blanked, so line numbers still match the file.
  defp code_lines(source) do
    ~r/"""\n.*?"""/s
    |> Regex.replace(source, fn heredoc -> String.replace(heredoc, ~r/[^\n]/, "") end)
    |> String.split("\n")
  end
end
