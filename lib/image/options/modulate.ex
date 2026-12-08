defmodule Image.Options.Modulate do
  @moduledoc """
  Options and option validation for `Image.modulate/2`.

  """

  import Image, only: :macros

  @typedoc """
  Valid options for `Image.modulate/2`.

  """
  @type modulate_option ::
          {:brightness, float()}
          | {:lightness, float()}
          | {:saturation, float()}
          | {:hue, integer()}

  @typedoc """
  Options applicable to Image.modulate/2

  """
  @type modulate_options :: [modulate_option()]

  @doc """
  Validate the options for `Image.modulate/2`.

  See `t:Image.Options.Modulate.modulate_options/0`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Examples

      iex> {:ok, options} = Image.Options.Modulate.validate_options([])
      iex> options.hue
      0

  """
  @spec validate_options(options :: modulate_options()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(options) when is_list(options) do
    options = Keyword.merge(default_options(), options)

    case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
      {:error, value} ->
        Image.Error.put_operation({:error, value}, :modulate)

      options ->
        {:ok, Map.new(options)}
    end
  end

  defp validate_option({:brightness, brightness}, options) when is_multiplier(brightness) do
    {:cont, options}
  end

  defp validate_option({:saturation, saturation}, options) when is_multiplier(saturation) do
    {:cont, options}
  end

  defp validate_option({:hue, hue}, options) when is_integer(hue) do
    {:cont, options}
  end

  defp validate_option({:lightness, threshold}, options) when is_number(threshold) do
    {:cont, options}
  end

  defp validate_option(option, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  defp invalid_option(option) do
    %Image.Error{
      reason: :invalid_option,
      operation: :modulate,
      value: option,
      message: "Invalid option or option value: #{inspect(option)}"
    }
  end

  # These defaults are appropriate for screen sharpening
  defp default_options do
    [
      brightness: 1.0,
      saturation: 1.0,
      lightness: 0.0,
      hue: 0
    ]
  end
end
