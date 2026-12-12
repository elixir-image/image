defmodule Image.Options.Text do
  @moduledoc """
  Options for text drawing.

  """

  alias Image.Pixel
  alias Vix.Vips.Image, as: Vimage

  # The weight names Pango markup accepts in a span's font_weight. The
  # names after `:ultraheavy` are its other names for the same weights.
  @font_weights [
    :thin,
    :ultralight,
    :light,
    :semilight,
    :book,
    :normal,
    :medium,
    :semibold,
    :bold,
    :ultrabold,
    :heavy,
    :ultraheavy,
    :extralight,
    :demilight,
    :regular,
    :demibold,
    :extrabold,
    :black,
    :extraheavy,
    :ultrablack,
    :extrablack
  ]

  @font_weight_names Map.new(@font_weights, &{Atom.to_string(&1), &1})

  @typedoc "A font weight name Pango accepts."
  @type font_weight ::
          :thin
          | :ultralight
          | :light
          | :semilight
          | :book
          | :normal
          | :medium
          | :semibold
          | :bold
          | :ultrabold
          | :heavy
          | :ultraheavy
          | :extralight
          | :demilight
          | :regular
          | :demibold
          | :extrabold
          | :black
          | :extraheavy
          | :ultrablack
          | :extrablack

  @type t :: [
          {:font, String.t()}
          | {:font_size, non_neg_integer() | [pos_integer(), ...]}
          | {:max_lines, pos_integer() | nil}
          | {:ellipsis, String.t()}
          | {:shorten_at, :word | :sentence}
          | {:dpi, pos_integer()}
          | {:text_fill_color, Pixel.t() | :markup}
          | {:text_stroke_width, pos_integer()}
          | {:font_weight, font_weight() | String.t() | 1..1000}
          | {:background_fill_color, Pixel.t()}
          | {:background_stroke_color, Pixel.t()}
          | {:background_stroke_width, pos_integer()}
          | {:background_stroke_opacity, float()}
          | {:background_fill_opacity, float()}
          | {:padding, [non_neg_integer(), ...]}
          | {:letter_spacing, :normal | integer()}
          | {:x, :center | :left | :right | non_neg_integer()}
          | {:y, :middle | :top | :bottom | non_neg_integer()}
          | {:width, non_neg_integer() | nil}
          | {:height, non_neg_integer() | nil}
          | {:fontfile, String.t() | nil}
          | {:align, :left | :right | :center}
          | {:justify, boolean()}
        ]

  # A map of options is trusted only when it is the map
  # `validate_options/1` returns, which always holds every default key.
  @doc false
  defguard is_validated(options)
           when is_map(options) and
                  is_map_key(options, :font) and
                  is_map_key(options, :font_size) and
                  is_map_key(options, :max_lines) and
                  is_map_key(options, :ellipsis) and
                  is_map_key(options, :shorten_at) and
                  is_map_key(options, :text_fill_color) and
                  is_map_key(options, :text_stroke_width) and
                  is_map_key(options, :font_weight) and
                  is_map_key(options, :background_fill_color) and
                  is_map_key(options, :background_stroke_color) and
                  is_map_key(options, :background_stroke_width) and
                  is_map_key(options, :background_stroke_opacity) and
                  is_map_key(options, :background_fill_opacity) and
                  is_map_key(options, :padding) and
                  is_map_key(options, :letter_spacing) and
                  is_map_key(options, :x) and
                  is_map_key(options, :y) and
                  is_map_key(options, :fontfile) and
                  is_map_key(options, :align) and
                  is_map_key(options, :justify)

  defp default_options do
    [
      font: "Helvetica",
      font_size: 50,
      max_lines: nil,
      ellipsis: "…",
      shorten_at: :word,
      text_fill_color: :white,
      text_stroke_width: 1,
      font_weight: :normal,
      background_fill_color: :none,
      background_stroke_color: :none,
      background_stroke_width: 1,
      background_stroke_opacity: 0.7,
      background_fill_opacity: 0.7,
      padding: [0, 0],
      letter_spacing: :normal,
      x: :center,
      y: :middle,
      fontfile: nil,
      align: :left,
      justify: false
    ]
  end

  @doc """
  Validate the options for `Image.Text.text/2`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Example

      iex> {:ok, options} = Image.Options.Text.validate_options([])
      iex> options.font
      "Helvetica"

  """
  @spec validate_options(options :: t()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(options) do
    if Keyword.keyword?(options) do
      validate_keyword_options(options)
    else
      {:error, not_keyword_list(options)}
    end
  end

  @doc false
  @spec not_keyword_list(term()) :: Image.Error.t()
  def not_keyword_list(options) do
    %Image.Error{
      reason: :invalid_argument,
      operation: :text,
      value: options,
      message: "Expected options to be a keyword list. Found #{inspect(options, limit: 4)}"
    }
  end

  defp validate_keyword_options(options) do
    options =
      default_options()
      |> merge(options)
      |> ensure_background_color_if_transparent_text()

    options =
      case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
        {:error, value} ->
          Image.Error.put_operation({:error, value}, :text)

        options ->
          {:ok, options}
      end

    case options do
      {:ok, options} ->
        options
        |> Map.new()
        |> ensure_width_if_height_specified()
        |> ensure_width_if_fitting()
        |> wrap(:ok)

      other ->
        other
    end
  end

  # The default :y is :middle if :height is specified
  # and :top if it is not. The default for :x is :center
  # if :width is specified and :left if not.
  defp merge(defaults, options) do
    defaults =
      if options[:height] do
        defaults
      else
        Keyword.put(defaults, :y, :top)
      end

    defaults =
      if options[:width] do
        defaults
      else
        Keyword.put(defaults, :x, :left)
      end

    Keyword.merge(defaults, options)
  end

  defp validate_option({:x, x}, options) when is_integer(x) and x >= 0 do
    {:cont, options}
  end

  defp validate_option({:y, y}, options) when is_integer(y) and y >= 0 do
    {:cont, options}
  end

  defp validate_option({:x, x}, options) when x in [:left, :center, :right] do
    {:cont, options}
  end

  defp validate_option({:y, y}, options) when y in [:top, :middle, :bottom] do
    {:cont, options}
  end

  defp validate_option({:width, width}, options) when is_integer(width) and width > 0 do
    {:cont, options}
  end

  defp validate_option({:width, nil}, options) do
    {:cont, options}
  end

  defp validate_option({:height, height}, options) when is_integer(height) and height > 0 do
    {:cont, options}
  end

  defp validate_option({:height, nil}, options) do
    {:cont, options}
  end

  defp validate_option({:font, font}, options) when is_binary(font) do
    {:cont, options}
  end

  # As Pango does, a name is matched in any case and with or without the
  # hyphen after its prefix, as in "Semi-Bold".
  defp validate_option({:font_weight = option, font_weight}, options)
       when is_atom(font_weight) or is_binary(font_weight) do
    name =
      font_weight
      |> to_string()
      |> String.downcase(:ascii)
      |> String.replace(~r/\A(semi|demi|ultra|extra)-/, "\\1")

    case @font_weight_names do
      %{^name => weight} -> {:cont, Keyword.put(options, option, weight)}
      _other -> {:halt, {:error, invalid_option(option, font_weight)}}
    end
  end

  defp validate_option({:font_weight, font_weight}, options)
       when is_integer(font_weight) and font_weight in 1..1000 do
    {:cont, options}
  end

  defp validate_option({:font_size, font_size}, options)
       when is_integer(font_size) and font_size >= 0 do
    {:cont, options}
  end

  # A list of sizes is tried largest first, so it is kept sorted that way.
  defp validate_option({:font_size = option, [_ | _] = font_sizes}, options) do
    if Enum.all?(font_sizes, &(is_integer(&1) and &1 > 0)) do
      sizes =
        font_sizes
        |> Enum.uniq()
        |> Enum.sort(:desc)

      {:cont, Keyword.put(options, option, sizes)}
    else
      {:halt, {:error, invalid_option(option, font_sizes)}}
    end
  end

  defp validate_option({:max_lines, max_lines}, options)
       when is_nil(max_lines) or (is_integer(max_lines) and max_lines > 0) do
    {:cont, options}
  end

  defp validate_option({:ellipsis, ellipsis}, options) when is_binary(ellipsis) do
    {:cont, options}
  end

  defp validate_option({:shorten_at, shorten_at}, options) when shorten_at in [:word, :sentence] do
    {:cont, options}
  end

  defp validate_option({:dpi, dpi}, options)
       when is_integer(dpi) and dpi > 0 do
    {:cont, options}
  end

  defp validate_option({:background_fill_color = option, color}, options) do
    validate_color(option, color, options)
  end

  defp validate_option({:background_stroke_color = option, color}, options) do
    validate_color(option, color, options)
  end

  # `:markup` defers the text color to the Pango markup, so there is no
  # color here for `validate_color/3` to validate.
  defp validate_option({:text_fill_color, :markup}, options) do
    {:cont, options}
  end

  defp validate_option({:text_fill_color = option, color}, options) do
    validate_color(option, color, options)
  end

  defp validate_option({:background_fill_opacity = option, opacity}, options) do
    validate_opacity(option, opacity, options)
  end

  defp validate_option({:background_stroke_opacity = option, opacity}, options) do
    validate_opacity(option, opacity, options)
  end

  defp validate_option({:text_stroke_width = option, width}, options) do
    validate_stroke_width(option, width, options)
  end

  defp validate_option({:background_stroke_width = option, width}, options) do
    validate_stroke_width(option, width, options)
  end

  defp validate_option({:padding, [left, right]}, options)
       when is_integer(left) and is_integer(right) and left >= 0 and right >= 0 do
    {:cont, options}
  end

  defp validate_option({:padding = option, padding}, options)
       when is_integer(padding) and padding >= 0 do
    {:cont, Keyword.put(options, option, [padding, padding])}
  end

  # If padding is related to a base image we defer calculating it
  # until we know the size of the text image.
  defp validate_option({:padding, %Vimage{}}, options) do
    {:cont, options}
  end

  defp validate_option({:letter_spacing, :normal}, options) do
    {:cont, options}
  end

  defp validate_option({:letter_spacing = option, letter_spacing}, options)
       when is_integer(letter_spacing) do
    {:cont, Keyword.put(options, option, letter_spacing)}
  end

  defp validate_option({:font_file, nil}, options) do
    options =
      options
      |> Keyword.delete(:font_file)

    {:cont, options}
  end

  # Deprecate :fontfile in favour of :font_file for consistency
  defp validate_option({:font_file, fontfile}, options) when is_binary(fontfile) do
    options =
      options
      |> Keyword.delete(:font_file)
      |> Keyword.put(:fontfile, fontfile)

    {:cont, options}
  end

  defp validate_option({:fontfile, nil}, options) do
    {:cont, options}
  end

  defp validate_option({:fontfile, font_file}, options) when is_binary(font_file) do
    {:cont, options}
  end

  defp validate_option({:align, :right}, options) do
    options = Keyword.put(options, :align, :VIPS_ALIGN_HIGH)
    {:cont, options}
  end

  defp validate_option({:align, :left}, options) do
    options = Keyword.put(options, :align, :VIPS_ALIGN_LOW)
    {:cont, options}
  end

  defp validate_option({:align, :center}, options) do
    options = Keyword.put(options, :align, :VIPS_ALIGN_CENTRE)
    {:cont, options}
  end

  defp validate_option({:align, align}, options)
       when align in [:VIPS_ALIGN_LOW, :VIPS_ALIGN_CENTRE, :VIPS_ALIGN_HIGH] do
    {:cont, options}
  end

  defp validate_option({:justify, justify}, options) do
    justify =
      if justify do
        true
      else
        false
      end

    {:cont, Keyword.put(options, :justify, justify)}
  end

  defp validate_option(option, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  # A color is any `t:Image.Pixel.t/0`, resolved to an sRGB hex string,
  # with alpha when the color has it, since the shapes are drawn as SVG.
  # `:none` and `:transparent` are kept as markers the renderers act on.
  @doc false
  def validate_color(option, color, options) do
    cond do
      color in [:none, "none", :transparent, "transparent"] ->
        {:cont, Keyword.put(options, option, :transparent)}

      (is_binary(color) or is_atom(color)) && String.downcase(to_string(color)) in ["none", ""] ->
        {:cont, Keyword.put(options, option, :none)}

      true ->
        resolve_color(option, color, options)
    end
  end

  defp resolve_color(option, color, options) do
    case Pixel.to_srgb(color) do
      {:ok, pixel} -> {:cont, Keyword.put(options, option, hex_from_pixel(pixel))}
      {:error, _reason} -> {:halt, {:error, invalid_option(option, color)}}
    end
  end

  defp hex_from_pixel(pixel) do
    :erlang.iolist_to_binary(["#" | Enum.map(pixel, &hex_byte/1)])
  end

  # Any `t:Image.Pixel.opacity/0`, normalized to the 0.0..1.0 fraction
  # the drawing operations multiply by.
  @doc false
  def validate_opacity(option, opacity, options) do
    case Image.Pixel.opacity_fraction(opacity) do
      {:ok, normalized} -> {:cont, Keyword.put(options, option, normalized)}
      {:error, _reason} -> {:halt, {:error, invalid_option(option, opacity)}}
    end
  end

  @doc false
  def validate_stroke_width(_option, width, options) when is_integer(width) and width > 0 do
    {:cont, options}
  end

  def validate_stroke_width(option, width, _options) do
    {:halt, {:error, invalid_option(option, width)}}
  end

  @doc false
  def invalid_option(option) do
    message = "Invalid option or option value: #{inspect(option)}"
    %Image.Error{reason: :invalid_option, operation: :text, value: option, message: message}
  end

  defp invalid_option(option, value) do
    message = "Invalid option or option value: #{option}: #{inspect(value)}"

    %Image.Error{
      reason: :invalid_option,
      operation: :text,
      value: {option, value},
      message: message
    }
  end

  # Applied to the merged keyword options before validation (validation
  # rewrites :none to :transparent, which would make this check
  # indistinguishable from an explicitly transparent background).
  defp ensure_background_color_if_transparent_text(options) do
    if options[:text_fill_color] in [:transparent, "transparent"] and
         options[:background_fill_color] in [:none, "none", nil] do
      Keyword.put(options, :background_fill_color, "black")
    else
      options
    end
  end

  defp ensure_width_if_height_specified(%{width: width, height: height} = options)
       when is_integer(width) and is_integer(height) do
    options
  end

  defp ensure_width_if_height_specified(%{width: nil, height: height})
       when is_integer(height) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :text,
       value: {:height, height},
       message: ":width must be specified if :height is specified"
     }}
  end

  defp ensure_width_if_height_specified(%{height: height}) when is_integer(height) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :text,
       value: {:height, height},
       message: ":width must be specified if :height is specified"
     }}
  end

  defp ensure_width_if_height_specified(options) do
    options
  end

  # Fitting text to lines wraps it, and only a width says where to wrap.
  defp ensure_width_if_fitting({:error, _reason} = error) do
    error
  end

  # A size of 0 asks libvips to choose the size, which leaves nothing to fit.
  defp ensure_width_if_fitting(%{max_lines: max_lines, font_size: 0})
       when is_integer(max_lines) do
    message = ":max_lines needs a :font_size, or a list of them, rather than 0"

    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :text,
       value: {:font_size, 0},
       message: message
     }}
  end

  defp ensure_width_if_fitting(%{width: width} = options) when is_integer(width) and width > 0 do
    options
  end

  defp ensure_width_if_fitting(%{font_size: font_sizes} = options) when is_list(font_sizes) do
    width_required(options, :font_size)
  end

  defp ensure_width_if_fitting(%{max_lines: max_lines} = options) when is_integer(max_lines) do
    width_required(options, :max_lines)
  end

  defp ensure_width_if_fitting(options) do
    options
  end

  defp width_required(options, option) do
    message = "A positive :width must be specified with #{inspect(option)}"

    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :text,
       value: {option, Map.get(options, option)},
       message: message
     }}
  end

  defp hex_byte(value) do
    value
    |> round()
    |> Integer.to_string(16)
    |> String.pad_leading(2, "0")
  end

  @doc false
  def wrap({:error, _} = error_return, _atom) do
    error_return
  end

  def wrap(term, atom) do
    {atom, term}
  end
end
