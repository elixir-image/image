defmodule Image.Options.Sharpen do
  @moduledoc """
  Options and option validation for `Image.sharpen/2`.

  """

  @typedoc """
  Valid options for `Image.sharpen/2`.

  """
  @type sharpen_option ::
          {:jagged_amount, float()}
          | {:flat_amount, float()}
          | {:max_darkening, float()}
          | {:max_brightening, float()}
          | {:threshold, float()}
          | {:sigma, float()}

  @typedoc """
  Options applicable to Image.sharpen/2

  """
  @type sharpen_options :: [sharpen_option()]

  @doc """
  Validate the options for `Image.sharpen/2`.

  See `t:Image.Options.Sharpen.sharpen_options/0`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Examples

      iex> {:ok, options} = Image.Options.Sharpen.validate_options([])
      iex> options.sigma
      1.0

  """
  @spec validate_options(options :: sharpen_options()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(options) when is_list(options) do
    options = Keyword.merge(default_options(), options)

    case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
      {:error, value} ->
        Image.Error.put_operation({:error, value}, :sharpen)

      options ->
        {:ok, Map.new(options)}
    end
  end

  defp validate_option({:sigma, sigma}, options)
       when is_number(sigma) and sigma > 0 and sigma <= 10 do
    {:cont, options}
  end

  defp validate_option({:jagged_amount, jagged_amount}, options)
       when is_number(jagged_amount) and jagged_amount >= 0 do
    {:cont, options}
  end

  defp validate_option({:flat_amount, flat_amount}, options)
       when is_number(flat_amount) and flat_amount >= 0 do
    {:cont, options}
  end

  defp validate_option({:threshold, threshold}, options)
       when is_number(threshold) and threshold >= 0 do
    {:cont, options}
  end

  defp validate_option({:max_brightening, max_brightening}, options)
       when is_number(max_brightening) and max_brightening >= 0 do
    {:cont, options}
  end

  defp validate_option({:max_darkening, max_darkening}, options)
       when is_number(max_darkening) and max_darkening >= 0 do
    {:cont, options}
  end

  defp validate_option(option, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  defp invalid_option(option) do
    %Image.Error{
      reason: :invalid_option,
      operation: :sharpen,
      value: option,
      message: "Invalid option or option value: #{inspect(option)}"
    }
  end

  # These defaults are appropriate for screen sharpening
  defp default_options do
    [
      jagged_amount: 3.0,
      flat_amount: 0.0,
      max_darkening: 20.0,
      max_brightening: 10.0,
      threshold: 2.0,
      sigma: 1.0
    ]
  end
end
