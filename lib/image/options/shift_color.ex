defmodule Image.Options.ShiftColor do
  @moduledoc """
  Options and option validation for `Image.shift_color/2`.

  """

  alias Image.Pixel

  @typedoc """
  Valid options for `Image.shift_color/2`.

  """
  @type shift_color_option ::
          {:color, Pixel.t()}
          | {:replace_with, Pixel.t()}
          | {:threshold, number()}

  @typedoc """
  Options list for `Image.shift_color/2`.

  """
  @type shift_color_options :: [shift_color_option()]

  @required_options [:color, :replace_with]

  # These name an opacity, not a color.
  @opacities [:none, :transparent, :opaque]

  @default_threshold 50
  @max_threshold 1000

  @doc """
  Validate the options for `Image.shift_color/2`.

  See `t:Image.Options.ShiftColor.shift_color_options/0`. The
  colors are resolved against the image by `Image.shift_color/2`,
  so an unknown color is not an error here.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Example

      iex> {:ok, options} = Image.Options.ShiftColor.validate_options(color: :red, replace_with: :blue)
      iex> options.threshold
      50

  """
  @spec validate_options(options :: shift_color_options()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(options) when is_list(options) do
    defaults = %{threshold: @default_threshold}

    with {:ok, options} <- Enum.reduce_while(options, {:ok, defaults}, &validate_option/2) do
      check_required(options)
    end
  end

  def validate_options(options) do
    {:error, invalid_option(options)}
  end

  defp validate_option({key, color} = option, _options)
       when key in @required_options and (is_nil(color) or color in @opacities) do
    {:halt, {:error, invalid_option(option)}}
  end

  defp validate_option({key, color}, {:ok, options}) when key in @required_options do
    {:cont, {:ok, Map.put(options, key, color)}}
  end

  defp validate_option({:threshold, threshold}, {:ok, options})
       when is_number(threshold) and threshold >= 0 and threshold <= @max_threshold do
    {:cont, {:ok, Map.put(options, :threshold, threshold)}}
  end

  defp validate_option(option, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  defp check_required(options) do
    case Enum.reject(@required_options, &is_map_key(options, &1)) do
      [] -> {:ok, options}
      [missing | _rest] -> {:error, missing_option(missing)}
    end
  end

  defp invalid_option(option) do
    %Image.Error{
      reason: :invalid_option,
      operation: :shift_color,
      value: option,
      message: "Invalid option or option value: #{inspect(option)}"
    }
  end

  defp missing_option(key) do
    %Image.Error{
      reason: :invalid_option,
      operation: :shift_color,
      value: key,
      message: "The option #{inspect(key)} is required"
    }
  end
end
