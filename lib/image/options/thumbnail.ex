defmodule Image.Options.Thumbnail do
  @moduledoc """
  Options and option validation for `Image.thumbnail/3`.

  """

  alias Image.Options.Crop
  alias Image.ICCProfile

  import ICCProfile, only: [is_inbuilt: 1]
  import Image, only: [is_size: 1]

  @typedoc """
  Options applicable to Image.thumbnail/3

  """
  @type thumbnail_options :: [
          {:autorotate, boolean()}
          | {:intent, Image.render_intent()}
          | {:export_icc_profile, ICCProfile.t()}
          | {:import_icc_profile, ICCProfile.t()}
          | {:linear, boolean()}
          | {:resize, resize_dimension()}
          | {:height, pos_integer()}
          | {:crop, Crop.crop_focus()}
          | {:fit, :fill | :contain | :cover}
          | {:fail_on, Image.Options.Open.fail_on()}
        ]

  @type resize_dimension :: :up | :down | :both | :force

  @fail_on_map %{
    none: :VIPS_FAIL_ON_NONE,
    truncated: :VIPS_FAIL_ON_TRUNCATED,
    error: :VIPS_FAIL_ON_ERROR,
    warning: :VIPS_FAIL_ON_WARNING
  }

  @fail_on Map.keys(@fail_on_map)

  @intent_map %{
    perceptual: :VIPS_INTENT_PERCEPTUAL,
    relative: :VIPS_INTENT_RELATIVE,
    saturation: :VIPS_INTENT_SATURATION,
    absolute: :VIPS_INTENT_ABSOLUTE
  }

  @intent Map.keys(@intent_map)

  @resize_map %{
    up: :VIPS_SIZE_UP,
    down: :VIPS_SIZE_DOWN,
    both: :VIPS_SIZE_BOTH,
    force: :VIPS_SIZE_FORCE
  }

  @resize Map.keys(@resize_map)

  @doc """
  Validate the options for `Image.resize/2`.

  See `t:Image.Options.Thumbnail.thumbnail_options/0`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a keyword list of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Example

      iex> Image.Options.Thumbnail.validate_options([])
      {:ok, []}

  """
  @spec validate_options(options :: thumbnail_options()) ::
          {:ok, Keyword.t()} | {:error, Image.error()}
  def validate_options(options) when is_list(options) do
    case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
      {:error, value} ->
        Image.Error.put_operation({:error, value}, :thumbnail)

      options ->
        {:ok, options}
    end
  end

  defp validate_option({:autorotate, autorotate}, options) when is_boolean(autorotate) do
    options =
      options
      |> Keyword.delete(:autorotate)
      |> Keyword.put(:"auto-rotate", autorotate)

    {:cont, options}
  end

  defp validate_option({:resize, resize}, options) when resize in @resize do
    resize = Map.fetch!(@resize_map, resize)

    options =
      options
      |> Keyword.delete(:resize)
      |> Keyword.put(:size, resize)

    {:cont, options}
  end

  defp validate_option({:crop, crop}, options) do
    Crop.validate_crop(crop, options)
  end

  defp validate_option({:fail_on, fail_on}, options) when fail_on in @fail_on do
    fail_on = Map.fetch!(@fail_on_map, fail_on)

    options =
      options
      |> Keyword.delete(:fail_on)
      |> Keyword.put(:"fail-on", fail_on)

    {:cont, options}
  end

  defp validate_option({:linear, linear}, options) when is_boolean(linear) do
    {:cont, options}
  end

  defp validate_option({:height, height}, options) when is_integer(height) and height > 0 do
    {:cont, options}
  end

  defp validate_option({:intent, intent}, options) when intent in @intent do
    intent = Map.fetch!(@intent_map, intent)
    {:cont, Keyword.put(options, :intent, intent)}
  end

  defp validate_option({:import_icc_profile, profile}, options)
       when is_inbuilt(profile) or is_binary(profile) do
    options =
      options
      |> Keyword.delete(:import_icc_profile)
      |> Keyword.put(:"import-profile", ICCProfile.vips_profile(profile))

    if ICCProfile.known?(profile) do
      {:cont, options}
    else
      {:halt,
       {:error,
        %Image.Error{
          reason: :unknown_icc_profile,
          operation: :thumbnail,
          value: profile,
          message: "The color profile #{inspect(profile)} is not known"
        }}}
    end
  end

  defp validate_option({:export_icc_profile, profile}, options)
       when is_inbuilt(profile) or is_binary(profile) do
    options =
      options
      |> Keyword.delete(:export_icc_profile)
      |> Keyword.put(:"export-profile", ICCProfile.vips_profile(profile))

    if ICCProfile.known?(profile) do
      {:cont, options}
    else
      {:halt,
       {:error,
        %Image.Error{
          reason: :unknown_icc_profile,
          operation: :thumbnail,
          value: profile,
          message: "The color profile #{inspect(profile)} is not known"
        }}}
    end
  end

  defp validate_option({:fit, :fill}, options) do
    options =
      options
      |> Keyword.put(:size, :VIPS_SIZE_FORCE)
      |> Keyword.delete(:fit)

    {:cont, options}
  end

  defp validate_option({:fit, :contain}, options) do
    options =
      options
      |> Keyword.put(:crop, :VIPS_INTERESTING_NONE)
      |> Keyword.put(:size, :VIPS_SIZE_BOTH)
      |> Keyword.delete(:fit)

    {:cont, options}
  end

  defp validate_option({:fit, :cover}, options) do
    current_crop = Keyword.get(options, :crop, :VIPS_INTERESTING_NONE)

    crop =
      if current_crop == :VIPS_INTERESTING_NONE do
        :VIPS_INTERESTING_CENTRE
      else
        current_crop
      end

    options =
      options
      |> Keyword.put(:crop, crop)
      |> Keyword.put(:size, :VIPS_SIZE_BOTH)
      |> Keyword.delete(:fit)

    {:cont, options}
  end

  defp validate_option(option, _options) do
    {:halt, {:error, invalid_option(option)}}
  end

  defp invalid_option(option) do
    %Image.Error{
      reason: :invalid_option,
      operation: :thumbnail,
      value: option,
      message: "Invalid Image.thumbnail option or option value: #{inspect(option)}"
    }
  end

  @doc false
  def validate_dimensions(dimensions, options) do
    case dimensions(String.split(dimensions, ["x"])) do
      width when is_size(width) ->
        {:ok, width, options}

      {width, height} when is_size(width) and is_size(height) ->
        {:ok, width, Keyword.put(options, :height, height)}

      _other ->
        {:error,
         %Image.Error{
           reason: :invalid_argument,
           operation: :thumbnail,
           value: dimensions,
           message: "Invalid dimensions. Found #{inspect(dimensions)}"
         }}
    end
  end

  defp dimensions([width]) do
    case Integer.parse(width) do
      {integer, ""} -> integer
      _other -> width
    end
  end

  defp dimensions([width, ""]) do
    dimensions([width])
  end

  defp dimensions([width, height]) do
    width = dimensions([width])
    height = dimensions([height])
    {width, height}
  end
end
