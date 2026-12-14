defmodule Image.Capability do
  @moduledoc false

  # Finds out which image formats the libvips in use can decode and
  # encode. A loader that is present is not enough: libheif reads the
  # header of a HEIC file even when it has no HEVC decoder, so decoding
  # is checked by decoding a pixel of a tiny sample, and encoding by
  # encoding a tiny image. Nothing is cached: each check takes well
  # under a millisecond.

  alias Image.Vips.Image, as: VipsImage
  alias Image.Vips.Operation

  @samples %{
    jpeg: "sample.jpg",
    png: "sample.png",
    webp: "sample.webp",
    gif: "sample.gif",
    tiff: "sample.tif",
    heic: "sample.heic",
    avif: "sample.avif",
    jxl: "sample.jxl",
    jp2: "sample.jp2",
    svg: "sample.svg"
  }

  # The suffix that selects each format's saver. libvips has no SVG
  # saver, so `:svg` is never encoded.
  @suffixes %{
    jpeg: ".jpg",
    png: ".png",
    webp: ".webp",
    gif: ".gif",
    tiff: ".tif",
    heic: ".heic",
    avif: ".avif",
    jxl: ".jxl",
    jp2: ".jp2"
  }

  @formats Map.keys(@samples)

  @doc false
  def formats do
    Enum.sort(@formats)
  end

  @doc false
  def decodes?(format) when format in @formats do
    case decode_sample(Map.fetch!(@samples, format)) do
      {:ok, _pixel} -> true
      {:error, _reason} -> false
    end
  end

  def decodes?(_format) do
    false
  end

  @doc false
  def encodes?(format) when is_map_key(@suffixes, format) do
    case encode_sample(Map.fetch!(@suffixes, format)) do
      {:ok, encoded} -> byte_size(encoded) > 0
      {:error, _reason} -> false
    end
  end

  def encodes?(_format) do
    false
  end

  # Decoding one pixel decodes the sample, where opening it reads only
  # the header.
  defp decode_sample(file) do
    path = Application.app_dir(:image, ["priv", "capability", file])

    with {:ok, sample} <- File.read(path),
         {:ok, image} <- VipsImage.new_from_buffer(sample) do
      Operation.getpoint(image, 0, 0)
    end
  end

  defp encode_sample(suffix) do
    with {:ok, image} <- Operation.black(2, 2, bands: 3) do
      VipsImage.write_to_buffer(image, suffix)
    end
  end
end
