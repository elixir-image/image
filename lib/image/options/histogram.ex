defmodule Image.Options.Histogram do
  @moduledoc """
  Options and option validation for `Image.Histogram.as_svg/2`.

  """

  @typedoc """
  Options applicable to `Image.Histogram.as_svg/2`.
  """
  @type histogram_option ::
          {:width, pos_integer() | :auto}
          | {:height, pos_integer() | :auto}

  @typedoc """
  Options list for `Image.Histogram.as_svg/2`.
  """
  @type histogram_options :: [histogram_option()]

  @doc """
  Validate the options for `Image.Histogram.as_svg/2`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Examples

      iex> {:ok, options} = Image.Options.Histogram.validate_options([])
      iex> options.width
      "auto"

  """
  @spec validate_options(options :: histogram_options()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(options) when is_list(options) do
    options = Keyword.merge(default_options(), options)

    case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
      {:error, value} ->
        Image.Error.put_operation({:error, value}, :histogram_as_svg)

      options ->
        {:ok, Map.new(options)}
    end
  end

  defp validate_option({:width, width}, options)
       when is_integer(width) and width > 0 do
    options = Keyword.put(options, :width, "#{width}px")
    {:cont, options}
  end

  defp validate_option({:height, height}, options)
       when is_integer(height) and height > 0 do
    options = Keyword.put(options, :height, "#{height}px")
    {:cont, options}
  end

  defp validate_option({:width, :auto}, options) do
    options = Keyword.put(options, :width, "auto")
    {:cont, options}
  end

  defp validate_option({:height, :auto}, options) do
    options = Keyword.put(options, :height, "auto")
    {:cont, options}
  end

  defp validate_option(option, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  defp invalid_option(option) do
    %Image.Error{
      reason: :invalid_option,
      operation: :histogram_as_svg,
      value: option,
      message: "Invalid option or option value: #{inspect(option)}"
    }
  end

  defp default_options do
    [
      width: :auto,
      height: :auto
    ]
  end
end
