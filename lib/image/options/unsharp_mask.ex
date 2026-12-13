defmodule Image.Options.UnsharpMask do
  @moduledoc """
  Options and option validation for `Image.unsharp_mask/2`.

  """

  @typedoc """
  Valid options for `Image.unsharp_mask/2`.

  """
  @type unsharp_mask_option ::
          {:average, :gaussian | :box}
          | {:sigma, number()}
          | {:radius, pos_integer()}
          | {:amount, number()}
          | {:threshold, number()}
          | {:alpha, :sharpen | :keep}

  @typedoc """
  Options list for `Image.unsharp_mask/2`.

  """
  @type unsharp_mask_options :: [unsharp_mask_option()]

  @min_sigma 0.01
  @max_sigma 1000
  @max_radius 4000
  @max_amount 1000

  @doc """
  Validate the options for `Image.unsharp_mask/2`.

  See `t:Image.Options.UnsharpMask.unsharp_mask_options/0`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a map of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Example

      iex> {:ok, options} = Image.Options.UnsharpMask.validate_options(sigma: 1.5)
      iex> {options.sigma, options.radius, options.amount}
      {1.5, 6, 1.0}

  """
  @spec validate_options(options :: unsharp_mask_options()) ::
          {:ok, map()} | {:error, Image.error()}
  def validate_options(options) when is_list(options) do
    options = Keyword.merge(default_options(), options)

    case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
      {:error, value} ->
        Image.Error.put_operation({:error, value}, :unsharp_mask)

      options ->
        {:ok, put_radius(Map.new(options))}
    end
  end

  defp validate_option({:average, average}, options) when average in [:gaussian, :box] do
    {:cont, options}
  end

  defp validate_option({:sigma, sigma}, options)
       when is_number(sigma) and sigma >= @min_sigma and sigma <= @max_sigma do
    {:cont, options}
  end

  defp validate_option({:radius, radius}, options) when radius in 1..@max_radius do
    {:cont, options}
  end

  defp validate_option({:amount, amount}, options)
       when is_number(amount) and amount >= -@max_amount and amount <= @max_amount do
    {:cont, options}
  end

  defp validate_option({:threshold, threshold}, options)
       when is_number(threshold) and threshold >= 0 and threshold <= 1 do
    {:cont, options}
  end

  defp validate_option({:alpha, alpha}, options) when alpha in [:sharpen, :keep] do
    {:cont, options}
  end

  defp validate_option(option, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  # Four sigma holds all but 0.01% of a gaussian, so a wider radius adds
  # nothing. It must not be kept, because the radius decides how far the image
  # is reduced for a wide average, and a narrow gaussian would be lost there.
  defp put_radius(%{average: :gaussian} = options) do
    reach = ceil(4 * options.sigma)
    Map.update(options, :radius, reach, &min(&1, reach))
  end

  defp put_radius(%{average: :box} = options) do
    Map.put_new(options, :radius, 1)
  end

  defp invalid_option(option) do
    %Image.Error{
      reason: :invalid_option,
      operation: :unsharp_mask,
      value: option,
      message: "Invalid option or option value: #{inspect(option)}"
    }
  end

  defp default_options do
    [
      average: :gaussian,
      sigma: 1.0,
      amount: 1.0,
      threshold: 0.0,
      alpha: :sharpen
    ]
  end
end
