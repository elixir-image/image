defmodule Image.TestSupport do
  @moduledoc false

  import ExUnit.Assertions
  alias Vix.Vips.Image, as: Vimage

  @images_path Path.join(__DIR__, "images")
  @validate_path Path.join(__DIR__, "validate")
  @acceptable_similarity 1.1

  # Probe libvips at compile time to discover which HEIF compression
  # encoders are actually built into the bundled libheif. The libvips
  # build always exposes `heifsave`, but the underlying libheif may
  # have been built without one or more of HEVC / AV1 / JPEG / AVC,
  # in which case those encoders return "Unsupported compression" at
  # runtime.
  @probe_image %{} && Vix.Vips.Operation.black!(2, 2)
  @heif_compressions [
    av1: :VIPS_FOREIGN_HEIF_COMPRESSION_AV1,
    hevc: :VIPS_FOREIGN_HEIF_COMPRESSION_HEVC,
    jpeg: :VIPS_FOREIGN_HEIF_COMPRESSION_JPEG,
    avc: :VIPS_FOREIGN_HEIF_COMPRESSION_AVC
  ]
  @supported_heif_compressions for {short, vips_atom} <- @heif_compressions,
                                   match?(
                                     {:ok, _},
                                     try do
                                       Vix.Vips.Operation.heifsave_buffer(@probe_image,
                                         compression: vips_atom
                                       )
                                     rescue
                                       _ -> :error
                                     end
                                   ),
                                   into: MapSet.new(),
                                   do: short

  @doc """
  Returns the set of HEIF compression encoders that the bundled
  libvips/libheif actually supports. Probed once at compile time.
  """
  def supported_heif_compressions, do: @supported_heif_compressions

  @doc """
  Returns true if the given HEIF compression atom (`:av1`, `:hevc`,
  `:jpeg`, `:avc`) is supported by the linked libvips/libheif.
  """
  def heif_compression_supported?(compression) do
    MapSet.member?(@supported_heif_compressions, compression)
  end

  def assert_files_equal(expected, result) do
    assert File.read!(expected) == File.read!(result)
  end

  def assert_images_equal(calculated_image, validate, similarity \\ @acceptable_similarity)

  def assert_images_equal(%Vimage{} = calculated_image, validate, similarity)
      when is_binary(validate) do
    validate_image = Image.open!(validate, access: :random)
    compare_images(calculated_image, validate_image, similarity)
  end

  def assert_images_equal(calculated, validate, similarity)
      when is_binary(calculated) and is_binary(validate) do
    validate_image = Image.open!(validate, access: :random)
    calculated_image = Image.open!(calculated, access: :random)

    compare_images(calculated_image, validate_image, similarity)
  end

  def assert_images_equal(%Vimage{} = calculated, %Vimage{} = validate, similarity) do
    compare_images(calculated, validate, similarity)
  end

  def image_path(name) do
    Path.join(@images_path, name)
  end

  # A JPEG with a readable header but only half its data: it opens, and
  # fails when its pixels are read.
  def broken_image(options \\ []) do
    whole = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))

    whole
    |> binary_part(0, div(byte_size(whole), 2))
    |> Image.from_binary!(options)
  end

  # The distinct colors of a small image with their pixel counts,
  # most frequent first. Walks every pixel in Elixir, so it is only for
  # the few-pixel images the tests build.
  def color_counts(%Vimage{} = image) do
    {:ok, rows} = Image.to_list(image)

    rows
    |> List.flatten()
    |> Enum.chunk_every(Image.bands(image))
    |> Enum.frequencies()
    |> Enum.sort_by(fn {color, count} -> {-count, color} end)
  end

  def validate_path(name) do
    Path.join(@validate_path, name)
  end

  # From: https://github.com/libvips/libvips/discussions/2232
  # Calculate a single number for the match between two images, calculate the sum
  # of squares of differences,
  def compare_images(calculated_image, validate_image, acceptable_similarity) do
    alias Image.Math
    validate_path = Image.filename(validate_image)

    {calculated_image, validate_image} =
      if Vimage.format(calculated_image) == Vimage.format(validate_image) do
        {calculated_image, validate_image}
      else
        {
          Vix.Vips.Operation.cast!(calculated_image, :VIPS_FORMAT_UCHAR),
          Vix.Vips.Operation.cast!(validate_image, :VIPS_FORMAT_UCHAR)
        }
      end

    similarity =
      calculated_image
      |> Math.subtract!(validate_image)
      |> Math.pow!(2)
      |> Vix.Vips.Operation.avg!()

    if similarity < acceptable_similarity do
      assert true
    else
      path = String.replace(validate_path, "validate", "did_not_match")

      comparison_image =
        Vix.Vips.Operation.relational!(
          calculated_image,
          validate_image,
          :VIPS_OPERATION_RELATIONAL_EQUAL
        )

      Image.write!(comparison_image, path)

      flunk(
        "Calculated image did not match pre-existing validation image. " <>
          "Similarity score was #{inspect(similarity)}. " <>
          "See the image at #{path} for the image diff."
      )
    end
  end
end
