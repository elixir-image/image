defmodule Image.Options.Vibrance do
  @moduledoc """
  Options and option validation for `Image.vibrance/2`.

  """

  @typedoc """
  Options applicable to Image.vibrance/3

  """
  @type vibrance_option :: {:threshold, 1..100}

  @typedoc """
  Options list for Image.vibrance/3

  """
  @type vibrance_options :: [vibrance_option()]

  @default_vibrance_threshold 60

  @doc """
  Validate the options for `Image.vibrance/3`.

  See `t:Image.Options.Vibrance.vibrance_options/0`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Examples

      iex> {:ok, options} = Image.Options.Vibrance.validate_options([])
      iex> options.threshold
      60

  """
  @spec validate_options(options :: vibrance_options()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(options) when is_list(options) do
    options = Keyword.merge(default_options(), options)

    case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
      {:error, value} ->
        Image.Error.put_operation({:error, value}, :vibrance)

      options ->
        {:ok, Map.new(options)}
    end
  end

  defp validate_option({:threshold, threshold}, options)
       when is_integer(threshold) and threshold in 1..100//1 do
    {:cont, options}
  end

  defp validate_option(option, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  defp invalid_option(option) do
    %Image.Error{
      reason: :invalid_option,
      operation: :vibrance,
      value: option,
      message: "Invalid option or option value: #{inspect(option)}"
    }
  end

  defp default_options do
    [
      threshold: @default_vibrance_threshold
    ]
  end
end
