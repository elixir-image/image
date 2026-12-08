defmodule Image.Options.Compare do
  @moduledoc """
  Options and option validation for `Image.compare/3`.

  """

  alias Vix.Vips.Image, as: Vimage
  import Image, only: :macros
  alias Image.Pixel

  @typedoc """
  Options applicable to `Image.compare/3`.

  """
  @type compare_option ::
          {:metric, metric()}
          | {:saturation, number()}
          | {:brightness, number()}
          | {:difference_boost, number()}
          | {:difference_color, Pixel.t()}

  @typedoc """
  The comparison metric used by `Image.compare/3`.

  """
  @type metric :: :ae | :mse | :rmse

  @type compare_options :: [compare_option()]

  # Used by Image.compare/3 and defines the
  # default metric to be used.
  @default_compare_metric :ae

  # When overlaying the difference on the original image,
  # use this color by default.
  @default_difference_color :red

  # Saturation for the base image when used with the
  # difference overlay.
  @default_saturation 1.0

  # Brightness for the base image when used with the
  # difference overlay.
  @default_brightness 1.0

  # How much to boost the colors of the difference
  # pixels.
  @default_boost 1.5

  # The valid comparison metrics
  @valid_metrics [:ae, :mse, :rmse]

  @doc """
  Validate the options for `Image.compare/3`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` the options apply to.

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, options} = Image.Options.Compare.validate_options(image, [])
      iex> options.metric
      :ae

  """
  @spec validate_options(image :: Vimage.t(), options :: compare_options()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(image, options) when is_list(options) do
    options = Keyword.merge(default_options(), options)

    case Enum.reduce_while(options, options, &validate_option(&1, image, &2)) do
      {:error, value} ->
        Image.Error.put_operation({:error, value}, :compare)

      options ->
        {:ok, Map.new(options)}
    end
  end

  defp validate_option({:metric, metric}, _image, options) when metric in @valid_metrics do
    {:cont, options}
  end

  defp validate_option({:saturation, saturation}, _image, options)
       when is_multiplier(saturation) do
    {:cont, options}
  end

  defp validate_option({:brightness, brightness}, _image, options)
       when is_multiplier(brightness) do
    {:cont, options}
  end

  defp validate_option({:difference_boost, difference_boost}, _image, options)
       when is_multiplier(difference_boost) do
    {:cont, options}
  end

  defp validate_option({:difference_color, color} = option, image, options) do
    case Pixel.to_pixel(image, color) do
      {:ok, pixel} -> {:cont, Keyword.put(options, :difference_color, pixel)}
      _other -> {:halt, {:error, invalid_option(option)}}
    end
  end

  defp validate_option(option, _image, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  defp invalid_option(option) do
    %Image.Error{
      reason: :invalid_option,
      operation: :compare,
      value: option,
      message: "Invalid option or option value: #{inspect(option)}"
    }
  end

  defp default_options do
    [
      metric: @default_compare_metric,
      difference_color: @default_difference_color,
      brightness: @default_brightness,
      saturation: @default_saturation,
      difference_boost: @default_boost
    ]
  end
end
