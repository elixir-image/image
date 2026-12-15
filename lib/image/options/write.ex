defmodule Image.Options.Write do
  @moduledoc """
  Options and option validation for `Image.write/3`.

  """

  # Map the keyword option to the
  # Vix option.

  alias Image.{BackgroundColor, GainMap, ICCProfile, Pixel}
  alias Vix.Vips.Image, as: Vimage
  import ICCProfile, only: [is_inbuilt: 1]

  @suffix_map %{
    ".jpg" => :jpg,
    ".jpeg" => :jpg,
    ".png" => :png,
    ".tif" => :tif,
    ".tiff" => :tif,
    ".heif" => :heif,
    ".heic" => :heif,
    ".avif" => :avif,
    ".jxl" => :jxl,
    ".jp2" => :jp2,
    ".gif" => :gif,
    ".webp" => :webp
  }

  @heif_compression_map %{
    hevc: :VIPS_FOREIGN_HEIF_COMPRESSION_HEVC,
    av1: :VIPS_FOREIGN_HEIF_COMPRESSION_AV1
  }

  @avif_compression_map %{
    av1: :VIPS_FOREIGN_HEIF_COMPRESSION_AV1,
    avc: :VIPS_FOREIGN_HEIF_COMPRESSION_AVC,
    jpeg: :VIPS_FOREIGN_HEIF_COMPRESSION_JPEG
  }

  # A compression this libvips was built without, or one the image does not
  # suit (CCITT fax needs one bit per sample), is an error from the save.
  @tiff_compression_map %{
    none: :VIPS_FOREIGN_TIFF_COMPRESSION_NONE,
    lzw: :VIPS_FOREIGN_TIFF_COMPRESSION_LZW,
    deflate: :VIPS_FOREIGN_TIFF_COMPRESSION_DEFLATE,
    jpeg: :VIPS_FOREIGN_TIFF_COMPRESSION_JPEG,
    packbits: :VIPS_FOREIGN_TIFF_COMPRESSION_PACKBITS,
    webp: :VIPS_FOREIGN_TIFF_COMPRESSION_WEBP,
    zstd: :VIPS_FOREIGN_TIFF_COMPRESSION_ZSTD,
    jp2k: :VIPS_FOREIGN_TIFF_COMPRESSION_JP2K,
    ccittfax4: :VIPS_FOREIGN_TIFF_COMPRESSION_CCITTFAX4
  }

  @suffix_keys Map.keys(@suffix_map)
  @suffix_values @suffix_map
                 |> Map.values()
                 |> Enum.uniq()

  # `:chroma_subsampling` selects the chroma layout for encoders
  # that support sub-sampling. Maps to libvips'
  # `subsample-mode` enum:
  #
  #   * `:auto` (default for libvips)  — let libvips pick.
  #   * `:on`                          — force 4:2:0 (the
  #                                      classic JPEG chroma
  #                                      sub-sample). Smaller
  #                                      files; fine for
  #                                      photographs.
  #   * `:off`                         — force 4:4:4 (full
  #                                      chroma resolution).
  #                                      Larger files; needed
  #                                      for sharp text and
  #                                      vibrant solid colours.
  #
  # Supported on JPEG, AVIF and JPEG 2000. Rejected on other formats.
  @subsample_mode_map %{
    auto: :VIPS_FOREIGN_SUBSAMPLE_AUTO,
    on: :VIPS_FOREIGN_SUBSAMPLE_ON,
    off: :VIPS_FOREIGN_SUBSAMPLE_OFF
  }

  @typedoc "Options for writing an image to a file with `Image.write/2`."
  @type image_write_options :: [
          {:quality, 1..100}
          | {:background, Pixel.t() | :average}
          | stream_write_option()
          | jpeg_write_option()
          | png_write_option()
          | tiff_write_option()
          | webp_write_option()
          | heif_write_option()
          | jxl_write_option()
          | jp2_write_option()
          | gif_write_option()
        ]

  @typedoc "Options for writing an image stream"
  @type stream_write_option ::
          {:buffer_size, non_neg_integer() | :unbuffered}
          | {:suffix, String.t()}

  @typedoc "Options for writing a jpeg file with `Image.write/2`."
  @type jpeg_write_option ::
          {:strip_metadata, boolean()}
          | {:icc_profile, Path.t()}
          | {:minimize_file_size, boolean()}

  @typedoc "Options for writing a png file with `Image.write/2`."
  @type png_write_option ::
          {:strip_metadata, boolean()}
          | {:icc_profile, Path.t()}
          | {:minimize_file_size, boolean()}
          | {:compression, 1..9}
          | {:effort, 1..10}

  @typedoc "Options for writing a tiff file with `Image.write/2`."
  @type tiff_write_option ::
          {:icc_profile, Path.t()}
          | {:pyramid, boolean()}
          | {:compression, tiff_compression()}

  @typedoc "Allowable compression types for tiff images."
  @type tiff_compression ::
          :none | :lzw | :deflate | :jpeg | :packbits | :webp | :zstd | :jp2k | :ccittfax4

  @typedoc "Options for writing a heif file with `Image.write/2`."
  @type heif_write_option ::
          {:compression, heif_compression()}
          | {:effort, 1..10}
          | {:minimize_file_size, boolean()}

  @typedoc "Options for writing a JPEG XL file with `Image.write/2`."
  @type jxl_write_option ::
          {:effort, 1..10}
          | {:lossy, boolean()}
          | {:strip_metadata, boolean()}
          | {:minimize_file_size, boolean()}

  @typedoc "Options for writing a JPEG 2000 file with `Image.write/2`."
  @type jp2_write_option ::
          {:quality, 1..100}
          | {:lossy, boolean()}
          | {:chroma_subsampling, :auto | :on | :off}
          | {:strip_metadata, boolean()}

  @typedoc "Options for writing a gif file with `Image.write/2`."
  @type gif_write_option ::
          {:interframe_maxerror, 0..32}
          | {:effort, 1..10}

  @typedoc "Options for writing a webp file with `Image.write/2`."
  @type webp_write_option ::
          {:icc_profile, Path.t()}
          | {:strip_metadata, boolean()}
          | {:minimize_file_size, boolean()}
          | {:effort, 1..10}

  @typedoc "Allowable compression types for heif images."
  @type heif_compression :: :hevc | :avc | :jpeg | :av1

  defguardp is_jpg(image_type) when image_type in [".jpg", ".jpeg"]

  defguardp is_png(image_type) when image_type in [".png"]

  defguardp is_webp(image_type) when image_type in [".webp"]

  defguardp is_tiff(image_type) when image_type in [".tiff", ".tif"]

  defguardp is_heif(image_type) when image_type in [".heif", ".heic"]

  defguardp is_avif(image_type) when image_type == ".avif"

  defguardp is_jxl(image_type) when image_type == ".jxl"

  defguardp is_jp2(image_type) when image_type == ".jp2"

  defguardp is_gif(image_type) when image_type in [".gif", ".GIF"]

  @doc false
  def validate_options(%Vimage{} = image, options, :require_suffix) when is_list(options) do
    case Keyword.fetch(options, :suffix) do
      {:ok, suffix} when not is_nil(suffix) ->
        validate_options(image, "", options)

      _other ->
        {:error,
         %Image.Error{
           reason: :missing_option,
           operation: :write,
           value: :suffix,
           message: "The option :suffix must be provided. Example: suffix: \".jpg\""
         }}
    end
  end

  def validate_options(%Vimage{} = image, path, options)
      when is_binary(path) and is_list(options) do
    # A nil `:background` or `:suffix` means "unset". Leave it out so the
    # format's own flatten (onto black) applies and the type comes from
    # the path, rather than trying to resolve nil.
    options = Enum.reject(options, &(match?({:background, nil}, &1) or match?({:suffix, nil}, &1)))

    with {:ok, image_type} <- image_type_from(Path.extname(path), options[:suffix]),
         {:ok, options} <- merge_image_type_options(options, image_type) do
      case Enum.reduce_while(options, options, &validate_option(&1, &2, image, image_type)) do
        {:error, value} ->
          Image.Error.put_operation({:error, value}, :write)

        options ->
          {:ok, options}
      end
    end
  end

  defp validate_option({:suffix, "." <> _suffix}, options, _image, _image_type) do
    {:cont, options}
  end

  # For a PNG, libvips reads `Q` only when it writes a palette (`:lossy`
  # or `:minimize_file_size`), as the quality of the quantisation: a
  # lower quality keeps fewer colours. A full-colour PNG ignores it.
  defp validate_option({:quality, quality}, options, _image, _image_type)
       when is_integer(quality) and quality in 1..100 do
    options =
      options
      |> Keyword.delete(:quality)
      |> Keyword.put(:Q, quality)

    {:cont, options}
  end

  defp validate_option({:buffer_size, buffer_size}, options, _image, _image_type)
       when (is_integer(buffer_size) and buffer_size >= 0) or buffer_size == :unbuffered do
    {:cont, options}
  end

  defp validate_option({:strip_metadata, strip?}, options, image, _image_type)
       when is_boolean(strip?) do
    options =
      options
      |> Keyword.delete(:strip_metadata)
      |> put_strip_metadata(strip?, image)

    {:cont, options}
  end

  defp validate_option({:progressive, progressive?}, options, _image, _image_type)
       when is_boolean(progressive?) do
    options =
      options
      |> Keyword.delete(:progressive)
      |> Keyword.put(:interlace, progressive?)

    {:cont, options}
  end

  defp validate_option({:compression, compression}, options, _image, image_type)
       when is_png(image_type) and compression in 1..9 do
    {:cont, options}
  end

  defp validate_option({:compression, compression}, options, _image, image_type)
       when is_heif(image_type) and is_map_key(@heif_compression_map, compression) do
    vips_compression = Map.fetch!(@heif_compression_map, compression)
    options = Keyword.put(options, :compression, vips_compression)

    {:cont, options}
  end

  defp validate_option({:compression, compression}, options, _image, image_type)
       when is_avif(image_type) and is_map_key(@avif_compression_map, compression) do
    vips_compression = Map.fetch!(@avif_compression_map, compression)
    options = Keyword.put(options, :compression, vips_compression)

    {:cont, options}
  end

  defp validate_option({:compression, compression}, options, _image, image_type)
       when is_tiff(image_type) and is_map_key(@tiff_compression_map, compression) do
    vips_compression = Map.fetch!(@tiff_compression_map, compression)

    options =
      options
      |> Keyword.put(:compression, vips_compression)
      |> put_fax_bitdepth(compression)

    {:cont, options}
  end

  # From: https://www.libvips.org/API/current/VipsForeignSave.html#vips-jpegsave
  # Applies only to jpeg save
  # For maximum compression with mozjpeg, a useful set of options is
  # strip, optimize-coding, interlace, optimize-scans, trellis-quant, quant_table=3.
  defp validate_option({:minimize_file_size, true}, options, image, image_type)
       when is_jpg(image_type) do
    options =
      options
      |> Keyword.delete(:minimize_file_size)
      |> put_strip_metadata(true, image)
      |> Keyword.put(:"optimize-coding", true)
      |> Keyword.put(:interlace, true)
      |> Keyword.put(:"optimize-scans", true)
      |> Keyword.put(:"trellis-quant", true)
      |> Keyword.put(:"quant-table", 3)

    {:cont, options}
  end

  # Quantize a png image
  defp validate_option({:minimize_file_size, true}, options, image, image_type)
       when is_png(image_type) do
    options =
      options
      |> Keyword.delete(:minimize_file_size)
      |> put_strip_metadata(true, image)
      |> Keyword.put(:palette, true)

    {:cont, options}
  end

  # For webp, apply min-size, strip, and mixed (allow mixed encoding which might reduce file size)
  defp validate_option({:minimize_file_size, true}, options, image, image_type)
       when is_webp(image_type) do
    options =
      options
      |> Keyword.delete(:minimize_file_size)
      |> Keyword.put(:"min-size", true)
      |> put_strip_metadata(true, image)
      |> Keyword.put(:mixed, true)

    {:cont, options}
  end

  # For HEIF, AVIF and JPEG XL, strip the metadata.
  defp validate_option({:minimize_file_size, true}, options, image, image_type)
       when is_heif(image_type) or is_avif(image_type) or is_jxl(image_type) do
    options =
      options
      |> Keyword.delete(:minimize_file_size)
      |> put_strip_metadata(true, image)

    {:cont, options}
  end

  # For tiff files, allow the :pyramid option
  defp validate_option({:pyramid, pyramid?}, options, _image, image_type)
       when is_tiff(image_type) and is_boolean(pyramid?) do
    {:cont, options}
  end

  defp validate_option({:minimize_file_size, false}, options, _image, image_type)
       when is_png(image_type) or is_jpg(image_type) or is_webp(image_type) or
              is_jxl(image_type) do
    options =
      options
      |> Keyword.delete(:minimize_file_size)

    {:cont, options}
  end

  # libvips' JPEG XL and JPEG 2000 savers ignore the `profile` option
  # (libvips/libvips#5387), so it is refused rather than silently dropped.
  defp validate_option({:icc_profile, profile}, options, _image, image_type)
       when not is_jxl(image_type) and not is_jp2(image_type) and
              (is_inbuilt(profile) or is_binary(profile)) do
    options =
      options
      |> Keyword.delete(:icc_profile)
      |> Keyword.put(:profile, ICCProfile.vips_profile(profile))

    if ICCProfile.known?(profile) do
      {:cont, options}
    else
      {:halt,
       {:error,
        %Image.Error{
          reason: :unknown_icc_profile,
          operation: :write,
          value: profile,
          message: "The color profile #{inspect(profile)} is not known"
        }}}
    end
  end

  # `:average` uses the image's average color and any other value is resolved
  # by `Image.BackgroundColor.resolve/2` (numbers, lists, CSS names, hex
  # strings). The resolved pixel's alpha band (opaque for `:average` on an
  # alpha image) is stripped.
  defp validate_option({:background, background}, options, image, _image_type) do
    case BackgroundColor.resolve(image, background) do
      {:ok, pixel} ->
        {:cont, Keyword.put(options, :background, Pixel.strip_alpha(pixel, image))}

      # The resolve error is already an %Image.Error{} with a more
      # specific message than invalid_option/1 would produce.
      {:error, reason} ->
        {:halt, {:error, reason}}
    end
  end

  defp validate_option({:effort, effort}, options, _image, image_type)
       when is_integer(effort) and effort in 1..10 and not is_jpg(image_type) and
              not is_tiff(image_type) and not is_jp2(image_type) do
    options = Keyword.put(options, :effort, conform_effort(effort, image_type))
    {:cont, options}
  end

  defp validate_option({:interframe_maxerror, int_max_error}, options, _image, image_type)
       when is_gif(image_type) and int_max_error in 0..32 do
    {:cont, options}
  end

  # `:lossy` is a friendly cross-format toggle that maps to the
  # right libvips knob per encoder:
  #
  #   * WebP / AVIF / JPEG XL / JPEG 2000 — `lossless: !lossy` (toggles the lossless
  #     wire format).
  #   * PNG         — `palette: lossy` (palette-quantised PNG is
  #     "lossy PNG"; equivalent to libvips' lossy png mode).
  #   * JPEG / GIF / TIFF / HEIF — not supported (JPEG is always
  #     lossy; GIF/TIFF lossiness is structural; HEIF is
  #     handled via `:compression`).
  defp validate_option({:lossy, lossy?}, options, _image, image_type)
       when is_webp(image_type) and is_boolean(lossy?) do
    options =
      options
      |> Keyword.delete(:lossy)
      |> Keyword.put(:lossless, not lossy?)

    {:cont, options}
  end

  defp validate_option({:lossy, lossy?}, options, _image, image_type)
       when (is_avif(image_type) or is_jxl(image_type) or is_jp2(image_type)) and
              is_boolean(lossy?) do
    options =
      options
      |> Keyword.delete(:lossy)
      |> Keyword.put(:lossless, not lossy?)

    {:cont, options}
  end

  defp validate_option({:lossy, lossy?}, options, _image, image_type)
       when is_png(image_type) and is_boolean(lossy?) do
    options =
      options
      |> Keyword.delete(:lossy)
      |> Keyword.put(:palette, lossy?)

    {:cont, options}
  end

  defp validate_option({:chroma_subsampling, mode}, options, _image, image_type)
       when (is_jpg(image_type) or is_avif(image_type) or is_jp2(image_type)) and
              is_map_key(@subsample_mode_map, mode) do
    options =
      options
      |> Keyword.delete(:chroma_subsampling)
      |> Keyword.put(:"subsample-mode", Map.fetch!(@subsample_mode_map, mode))

    {:cont, options}
  end

  defp validate_option(option, _options, _image, image_type) do
    {:halt, {:error, invalid_option(option, image_type)}}
  end

  defp invalid_option(option, image_type) do
    %Image.Error{
      reason: :invalid_option,
      operation: :write,
      value: option,
      message:
        "Invalid option or option value: #{inspect(option)} " <>
          "for image type #{inspect(image_type)}"
    }
  end

  defp merge_image_type_options(options, suffix) when suffix in @suffix_keys do
    suffix_option = Map.fetch!(@suffix_map, suffix)
    {format_opts, options} = Keyword.pop(options, suffix_option, [])
    options = delete_all_type_options(options)

    {:ok, Keyword.merge(options, format_opts)}
  end

  defp merge_image_type_options(_options, suffix) do
    {:error,
     %Image.Error{
       reason: :unknown_image_type,
       operation: :write,
       value: suffix,
       message: "Unknown image type #{inspect(suffix)}"
     }}
  end

  defp delete_all_type_options(options) do
    Enum.reduce(@suffix_values, options, &Keyword.delete(&2, &1))
  end

  # Range 1..10
  # CCITT fax compression is defined for one bit per sample only, so a
  # one-band image is written at one bit, its values above half the range
  # set. libvips refuses an image of more bands.
  defp put_fax_bitdepth(options, :ccittfax4) do
    Keyword.put(options, :bitdepth, 1)
  end

  defp put_fax_bitdepth(options, _compression) do
    options
  end

  defp conform_effort(effort, ".png") do
    effort
  end

  # Range 1..10
  defp conform_effort(effort, image_type) when is_gif(image_type) do
    effort
  end

  # Range 1..10
  defp conform_effort(effort, image_type) when is_jxl(image_type) do
    effort
  end

  # Range 0..9
  defp conform_effort(effort, image_type) when is_heif(image_type) or is_avif(image_type) do
    effort - 1
  end

  # Range 0..6
  defp conform_effort(effort, ".webp") do
    round(effort / 10 * 6)
  end

  # libvips 8.15 deprecated the boolean `strip` save option in favour of the
  # `keep` flag. Vix removes deprecated properties from the operation it builds,
  # so passing `strip: true` to `Vix.Vips.Image.write_to_file/3` is silently
  # ignored on libvips >= 8.15 and no metadata is stripped. The `:memory`, stream
  # and `Plug.Conn` targets escaped the bug because they serialise the options
  # into a libvips filename suffix string (e.g. `".jpg[strip=true]"`) which is
  # parsed by libvips' own option parser, and that parser still honours the
  # deprecated `strip` alias.
  #
  # Emit the modern `keep` flag where it exists, so `strip: true` is converted to
  # `keep: [:VIPS_FOREIGN_KEEP_NONE]`, and fall back to `strip` on libvips < 8.15
  # where `keep` does not exist.
  defp put_strip_metadata(options, false, _image) do
    options
  end

  defp put_strip_metadata(options, true, image) do
    if keep_option_supported?() do
      Keyword.put(options, :keep, strip_keep(image))
    else
      Keyword.put(options, :strip, true)
    end
  end

  # A gain map is image data rather than metadata, so stripping keeps it and
  # the HDR rendition survives while EXIF (including GPS), XMP and IPTC are
  # removed. A gain map only exists on libvips 8.18 and later, where the flag
  # is known. An ICC profile that the colors of the image depend on is kept for
  # the same reason. Without it, an image with a gain map is marked as sRGB.
  defp strip_keep(image) do
    case {ICCProfile.required?(image), GainMap.gain_map?(image)} do
      {false, false} -> [:VIPS_FOREIGN_KEEP_NONE]
      {true, false} -> [:VIPS_FOREIGN_KEEP_ICC]
      {false, true} -> [:VIPS_FOREIGN_KEEP_GAINMAP]
      {true, true} -> [:VIPS_FOREIGN_KEEP_ICC, :VIPS_FOREIGN_KEEP_GAINMAP]
    end
  end

  defp keep_option_supported? do
    case Image.vips_version() do
      {:ok, version} -> Version.compare(version, "8.15.0") != :lt
      _other -> false
    end
  end

  defp image_type_from("", "." <> extension = suffix) when extension != "" do
    {:ok, String.downcase(suffix)}
  end

  defp image_type_from(extname, _suffix) when is_binary(extname) and extname != "" do
    {:ok, String.downcase(extname)}
  end

  defp image_type_from(_extname, suffix) when not is_nil(suffix) do
    message =
      "Expected :suffix to be a file extension string such as \".png\". " <>
        "Found #{inspect(suffix)}"

    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :write,
       value: {:suffix, suffix},
       message: message
     }}
  end

  defp image_type_from(_extname, _suffix) do
    message =
      "Cannot determine the image type. The path has no file extension " <>
        "and no :suffix option was provided"

    {:error, %Image.Error{reason: :unknown_image_type, operation: :write, message: message}}
  end
end
