defmodule Image.Options.New do
  @moduledoc """
  Options for new images.

  """
  alias Image.{Pixel, BandFormat, Interpretation}

  @type t :: [
          {:bands, pos_integer()}
          | {:format, Image.BandFormat.t()}
          | {:colorspace, Image.Interpretation.t()}
          | {:color, float() | Image.pixel()}
          | {:x_res, number()}
          | {:y_res, number()}
          | {:x_offset, number()}
          | {:y_offset, number()}
        ]

  @default_bands 3

  @numeric_options [:x_res, :y_res, :x_offset, :y_offset, :bands]

  # Interpretations a named color is converted into with libvips
  # `colourspace`. sRGB (and its generic RGB alias) needs no
  # conversion, and multiband, histogram, fourier and matrix are not
  # color spaces, so a named color is left as sRGB values for those.
  @not_converted [
    :VIPS_INTERPRETATION_sRGB,
    :VIPS_INTERPRETATION_RGB,
    :VIPS_INTERPRETATION_MULTIBAND,
    :VIPS_INTERPRETATION_HISTOGRAM,
    :VIPS_INTERPRETATION_FOURIER,
    :VIPS_INTERPRETATION_MATRIX
  ]

  defp default_options do
    [
      format: {:u, 8},
      colorspace: :srgb,
      color: 0,
      x_res: 0,
      y_res: 0,
      x_offset: 0,
      y_offset: 0
    ]
  end

  @doc """
  Validate the options for `Image.new/2`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied. When a
    named color is given with a color space other than sRGB,
    `:convert_to` holds the libvips interpretation to convert
    the color into, and `:format` is `nil` unless it was given
    explicitly, meaning the converted format is kept. Otherwise
    `:convert_to` is `nil`, or

  * `{:error, reason}`.

  ### Examples

      iex> {:ok, options} = Image.Options.New.validate_options([])
      iex> options.bands
      3

  """
  @spec validate_options(options :: t()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(options) do
    explicit_format? = Keyword.has_key?(options, :format)
    options = Keyword.merge(default_options(), options)

    options =
      case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
        {:error, value} ->
          Image.Error.put_operation({:error, value}, :new)

        options ->
          {:ok, options}
      end

    case options do
      {:ok, options} ->
        options
        |> Map.new()
        |> set_default_bands()
        |> set_conversion(explicit_format?)

      other ->
        other
    end
  end

  defp validate_option({:format, format}, options) when is_tuple(format) do
    case BandFormat.image_format_from_nx(format) do
      {:ok, format} ->
        {:cont, Keyword.put(options, :format, format)}

      {:error, reason} ->
        {:halt, {:error, reason}}
    end
  end

  defp validate_option({:format, format}, options) when is_atom(format) do
    case BandFormat.nx_format(format) do
      {:ok, _nx_type} ->
        {:cont, options}

      {:error, reason} ->
        {:halt, {:error, reason}}
    end
  end

  defp validate_option({:colorspace, colorspace}, options) do
    case Interpretation.validate_interpretation(colorspace) do
      {:ok, colorspace} ->
        {:cont, Keyword.put(options, :colorspace, colorspace)}

      {:error, reason} ->
        {:halt, {:error, reason}}
    end
  end

  defp validate_option({option, value}, options)
       when option in @numeric_options and is_number(value) and value >= 0 do
    {:cont, options}
  end

  defp validate_option({:color, color}, options) when is_integer(color) do
    {:cont, Keyword.put(options, :color, color)}
  end

  # A pre-encoded numeric list (any length 1..5) is passed through
  # untouched. This is the path used internally by callers that
  # already produced a pixel for a particular interpretation
  # (Image.if_then_else, Image.replace_color, k-means, etc).
  defp validate_option({:color, color}, options)
       when is_list(color) and color != [] and length(color) <= 5 do
    if Enum.all?(color, &is_number/1) do
      {:cont, Keyword.put(options, :color, color)}
    else
      named_color(color, options)
    end
  end

  defp validate_option({:color, color}, options) do
    named_color(color, options)
  end

  defp validate_option({option, value}, _options) do
    {:halt, {:error, invalid_option(option, value)}}
  end

  # A color that is not pre-encoded is resolved to sRGB values, and
  # marked so that it can be converted into the requested color space.
  defp named_color(color, options) do
    case Pixel.to_srgb(color) do
      {:ok, pixel} ->
        options =
          options
          |> Keyword.put(:color, pixel)
          |> Keyword.put(:named_color, true)

        {:cont, options}

      {:error, reason} ->
        {:halt, {:error, reason}}
    end
  end

  defp set_default_bands(%{bands: _bands} = options) do
    options
  end

  defp set_default_bands(%{color: color} = options) when is_integer(color) do
    Map.put(options, :bands, @default_bands)
  end

  defp set_default_bands(%{color: color} = options) when is_list(color) do
    Map.put(options, :bands, length(color))
  end

  defp set_conversion(%{named_color: true, colorspace: colorspace} = options, explicit_format?)
       when colorspace not in @not_converted do
    options = Map.delete(options, :named_color)

    cond do
      colorspace == :VIPS_INTERPRETATION_LABQ and options.bands > 3 ->
        {:error, labq_alpha(options.color)}

      explicit_format? ->
        {:ok, Map.put(options, :convert_to, colorspace)}

      true ->
        {:ok, Map.merge(options, %{convert_to: colorspace, format: nil})}
    end
  end

  defp set_conversion(options, _explicit_format?) do
    options =
      options
      |> Map.delete(:named_color)
      |> Map.put(:convert_to, nil)

    {:ok, options}
  end

  defp labq_alpha(color) do
    %Image.Error{
      reason: :has_alpha_band,
      operation: :new,
      value: color,
      message: "A LabQ image cannot hold an alpha band, but the color #{inspect(color)} has one"
    }
  end

  defp invalid_option(option, value) do
    message = "Invalid option or option value: #{option}: #{inspect(value)}"
    %Image.Error{reason: :invalid_option, operation: :new, value: {option, value}, message: message}
  end
end
