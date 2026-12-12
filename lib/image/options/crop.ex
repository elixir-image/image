defmodule Image.Options.Crop do
  @moduledoc """
  Options and option validation for `Image.crop/5`.

  """

  import Image,
    only: [
      is_size: 1,
      is_percent: 1,
      is_positive_percent: 1,
      is_box: 4
    ]

  @typedoc """
  Options applicable to cropping an
  image.

  Currently there are no options.

  """
  @type crop_options :: []

  @typedoc """
  Indicates how to determine where to crop
  an image to fill a target area.

  * `:none` means the image will be reduced
    to fit the required bounding box and
    no cropping will occur.

  * `:center` means crop from the center of
    the image. The central part of the image
    will be returned, cropped to fill the
    bounding box.

  * `:entropy` uses an entropy measure.

  * `:attention` means crop the image by looking
    for features likely to draw human attention.

  * `:low` means position the crop towards the
    low coordinate. This means the bottom part
    of the image remains after the crop.

  * `:high` means position the crop towards the
    high coordinate. This means the top part
    of the image remains after the crop.

  """
  @type crop_focus :: :none | :center | :entropy | :attention | :low | :high

  # The meaning of :low and :high are deliberately
  # Although the verb is crop (to remove) most
  # would expect this verb to describe what remains
  # after cropping. Indeed that is already the behaviour for
  # :center and :attention.

  # Note too that we use US English spelling as opposed
  # to the libvips British English spelling. The
  # assumption being that most developers expect
  # US English.

  @crop_map %{
    none: :VIPS_INTERESTING_NONE,
    center: :VIPS_INTERESTING_CENTRE,
    entropy: :VIPS_INTERESTING_ENTROPY,
    attention: :VIPS_INTERESTING_ATTENTION,
    low: :VIPS_INTERESTING_HIGH,
    high: :VIPS_INTERESTING_LOW
  }

  @crop Map.keys(@crop_map)
  @inverse_crop Map.values(@crop_map)

  @doc """
  Validates options to `Image.crop/5`.

  ### Arguments

  * `options` is a keyword list of options.

  ### Returns

  * `{:ok, validated_options}` where `validated_options` is
    a keyword list of the options with their defaults applied, or

  * `{:error, reason}`.

  ### Example

      iex> Image.Options.Crop.validate_options([])
      {:ok, []}

  """
  @spec validate_options(options :: crop_options()) ::
          {:ok, Keyword.t()} | {:error, Image.error()}
  def validate_options(options) do
    case Enum.reduce_while(options, options, &validate_option(&1, &2)) do
      {:error, value} ->
        Image.Error.put_operation({:error, value}, :crop)

      options ->
        {:ok, options}
    end
  end

  defp validate_option(_other, options) do
    {:cont, options}
  end

  @doc false
  def validate_crop(crop, options) when crop in @crop do
    crop = Map.fetch!(@crop_map, crop)
    {:cont, Keyword.put(options, :crop, crop)}
  end

  def validate_crop(crop, options) when crop in @inverse_crop do
    {:cont, Keyword.put(options, :crop, crop)}
  end

  def validate_crop(crop, _options) do
    {:halt, {:error, invalid_crop(crop)}}
  end

  @doc false

  # Resolves a crop box to pixels, then checks it lies wholly inside the
  # image. libvips would reject a box that does not, but only with a
  # message string.
  def normalize_box(dims, left, top, width, height) do
    given = {left, top, width, height}

    case resolve_box(dims, left, top, width, height) do
      {_left, _top, resolved_width, resolved_height}
      when resolved_width < 1 or resolved_height < 1 ->
        {:error, empty_box_error(given, resolved_width, resolved_height)}

      {_left, _top, _width, _height} = box ->
        check_in_bounds(dims, box, given)

      {:error, _reason} = error ->
        error
    end
  end

  defp check_in_bounds({w, h}, {left, top, width, height} = box, given) do
    if left >= 0 and top >= 0 and left + width <= w and top + height <= h do
      box
    else
      {:error,
       crop_error(
         :out_of_bounds,
         given,
         "Cannot define a crop region that extends past the edge of the image. " <>
           "Image size is {#{inspect(w)}, #{inspect(h)}} but the requested crop " <>
           "covers x #{left}..#{left + width - 1} and y #{top}..#{top + height - 1}"
       )}
    end
  end

  # Returns the position and size in pixels of a span given as fractions
  # of `extent`. A negative position places the span's far edge that
  # fraction in from the far edge of the image. It is returned as the
  # negative pixel position `from_far_edge/3` resolves to the span's near
  # edge, unless the span is flush with the far edge, where the pixel
  # position would be 0 and so is returned as the near edge itself.
  defp fractional_span(position, size, extent) when position < 0 do
    far = round((1.0 + position) * extent)
    near = round((1.0 + position - size) * extent)

    if far < extent do
      {far - extent, far - near}
    else
      {near, far - near}
    end
  end

  defp fractional_span(position, size, extent) do
    near = round(position * extent)
    far = round((position + size) * extent)
    {near, far - near}
  end

  defp far_fraction(position, extent, size) do
    pixels = round(position * extent)

    if pixels < 0 do
      pixels
    else
      extent - size
    end
  end

  defp from_far_edge(position, extent, size) when position < 0 do
    extent + position - size
  end

  defp from_far_edge(position, _extent, _size) do
    position
  end

  defp resolve_box({w, h}, _left, _top, width, height)
       when is_number(width) and is_number(height) and (w < width or h < height) do
    {:error,
     crop_error(
       :crop_too_large,
       {width, height},
       "Cannot define a crop region that is larger than the image. " <>
         "Image size is {#{inspect(w)}, #{inspect(h)}} but requested " <>
         "crop is {#{inspect(width)}, #{inspect(height)}}"
     )}
  end

  # A size under one pixel, given or rounded from a fraction, is returned
  # unresolved so that `normalize_box/5` reports it with the arguments
  # the caller gave.
  defp resolve_box(_dims, left, top, width, height)
       when is_integer(width) and is_integer(height) and (width < 1 or height < 1) do
    {left, top, width, height}
  end

  # A symbolic position with a fractional size is a proportional
  # position, so it is turned into the fraction it stands for and then
  # resolved as a span like any other: `:center` with a size of 0.5
  # crops the same box as 0.25 with a size of 0.5.
  defp resolve_box(dims, left, top, width, height)
       when left in [:left, :center, :right] and is_positive_percent(width) do
    resolve_box(dims, symbolic_fraction(left, width), top, width, height)
  end

  defp resolve_box(dims, left, top, width, height)
       when top in [:top, :middle, :bottom] and is_positive_percent(height) do
    resolve_box(dims, left, symbolic_fraction(top, height), width, height)
  end

  # A fractional position with a fractional size is resolved as a span:
  # both edges are rounded and the size is their difference, so the two
  # halves of an odd-sized image (0.0 + 0.5 and 0.5 + 0.5) both fit and
  # meet without a gap.
  defp resolve_box({w, _h} = dims, left, top, width, height)
       when is_percent(left) and is_positive_percent(width) do
    {left, width} = fractional_span(left, width, w)
    resolve_box(dims, left, top, width, height)
  end

  defp resolve_box({_w, h} = dims, left, top, width, height)
       when is_percent(top) and is_positive_percent(height) do
    {top, height} = fractional_span(top, height, h)
    resolve_box(dims, left, top, width, height)
  end

  # A negative fractional position with a size in pixels becomes a
  # negative pixel position, except that a fraction rounding to 0 pixels
  # (-0.004 of 100) is flush with the far edge, not the near edge.
  defp resolve_box({w, _h} = dims, left, top, width, height)
       when is_percent(left) and left < 0 and is_integer(width) do
    resolve_box(dims, far_fraction(left, w, width), top, width, height)
  end

  defp resolve_box({_w, h} = dims, left, top, width, height)
       when is_percent(top) and top < 0 and is_integer(height) do
    resolve_box(dims, left, far_fraction(top, h, height), width, height)
  end

  defp resolve_box({w, _h} = dims, left, top, width, height) when is_percent(left) do
    resolve_box(dims, round(left * w), top, width, height)
  end

  defp resolve_box({_w, h} = dims, left, top, width, height) when is_percent(top) do
    resolve_box(dims, left, round(top * h), width, height)
  end

  defp resolve_box({w, _h} = dims, left, top, width, height) when is_positive_percent(width) do
    resolve_box(dims, left, top, round(width * w), height)
  end

  defp resolve_box({_w, h} = dims, left, top, width, height) when is_positive_percent(height) do
    resolve_box(dims, left, top, width, round(height * h))
  end

  defp resolve_box({w, h}, :center, top, width, height) when is_size(width) and is_size(height) do
    left = round((w - width) / 2)
    resolve_box({w, h}, left, top, width, height)
  end

  defp resolve_box({w, h}, :left, top, width, height) when is_size(width) and is_size(height) do
    resolve_box({w, h}, 0, top, width, height)
  end

  defp resolve_box({w, h}, :right, top, width, height) when is_size(width) and is_size(height) do
    resolve_box({w, h}, w - width, top, width, height)
  end

  defp resolve_box({w, h}, left, :middle, width, height) when is_size(width) and is_size(height) do
    top = round((h - height) / 2)
    resolve_box({w, h}, left, top, width, height)
  end

  defp resolve_box({w, h}, left, :top, width, height) when is_size(width) and is_size(height) do
    resolve_box({w, h}, left, 0, width, height)
  end

  defp resolve_box({w, h}, left, :bottom, width, height) when is_size(width) and is_size(height) do
    resolve_box({w, h}, left, h - height, width, height)
  end

  # A negative position is measured from the right or bottom edge. It is
  # resolved once, here: resolving it again would let a position further
  # out than the image wrap round to an unrelated place, and would never
  # finish for a box as wide or as tall as the image.
  defp resolve_box({w, h}, left, top, width, height)
       when is_integer(left) and is_integer(top) and is_size(width) and is_size(height) and
              (left < 0 or top < 0) do
    {from_far_edge(left, w, width), from_far_edge(top, h, height), width, height}
  end

  defp resolve_box(_dims, left, top, width, height) when is_box(left, top, width, height) do
    {left, top, width, height}
  end

  defp resolve_box(_dims, _left, _top, width, _height)
       when not is_integer(width) and not is_positive_percent(width) do
    {:error, size_error(:width, width)}
  end

  defp resolve_box(_dims, _left, _top, _width, height)
       when not is_integer(height) and not is_positive_percent(height) do
    {:error, size_error(:height, height)}
  end

  defp resolve_box(_dims, left, _top, _width, _height)
       when not is_integer(left) and not is_positive_percent(left) do
    {:error, location_error(:left, left)}
  end

  defp resolve_box(_dims, _left, top, _width, _height)
       when not is_integer(top) and not is_positive_percent(top) do
    {:error, location_error(:top, top)}
  end

  defp resolve_box(_dims, left, top, width, height) do
    {:error,
     crop_error(
       :invalid_argument,
       {left, top, width, height},
       "Cannot define a crop region at position {#{inspect(left)}, #{inspect(top)}} " <>
         "with width #{inspect(width)} and height #{inspect(height)}"
     )}
  end

  defp symbolic_fraction(position, _size) when position in [:left, :top] do
    0.0
  end

  defp symbolic_fraction(position, size) when position in [:center, :middle] do
    (1.0 - size) / 2
  end

  defp symbolic_fraction(position, size) when position in [:right, :bottom] do
    1.0 - size
  end

  defp empty_box_error({_left, _top, width, height}, resolved_width, resolved_height) do
    crop_error(
      :invalid_argument,
      {width, height},
      "Cannot define a crop region less than one pixel wide or high. " <>
        "Width #{inspect(width)} and height #{inspect(height)} resolve to " <>
        "#{resolved_width} by #{resolved_height} pixels"
    )
  end

  defp size_error(dim, size) do
    crop_error(
      :invalid_argument,
      size,
      "#{dim} must be a percentage expressed as a float greater than 0.0 and " <>
        "less than or equal to 1.0. Found #{inspect(size)}"
    )
  end

  defp location_error(dim, size) do
    crop_error(
      :invalid_argument,
      size,
      "#{dim} must be a percentage expressed as a float between -1.0 and 1.0. " <>
        "Found #{inspect(size)}"
    )
  end

  defp invalid_crop(crop) do
    crop_error(
      :invalid_option,
      {:crop, crop},
      "Invalid crop option #{inspect(crop)}. Valid values are #{inspect(@crop)}",
      nil
    )
  end

  # The `:crop` option is shared with `Image.thumbnail/3`, so its error
  # names no operation. The crop region errors come from `Image.crop/5`.
  defp crop_error(reason, value, message, operation \\ :crop) do
    %Image.Error{reason: reason, operation: operation, value: value, message: message}
  end
end
