defmodule Image.ColorHistogram do
  @moduledoc """
  Bins the colours of an image into a weighted Oklab point set for
  `Color.Palette.KMeans.fit/3`.

  Clustering every pixel of an image is wasteful: a photograph has
  millions of pixels but far fewer distinct colours once nearly
  identical ones are grouped. This module groups the sRGB pixels of
  an image into 32 768 bins by the top five bits of each channel and
  records, for each bin, its pixel count and its mean colour. The
  mean, not the bin centre, is the bin's point, so a centroid
  computed from the bins is the same weighted mean that clustering
  every pixel would compute for the same assignment.

  The binning is one pass of libvips' `hist_find_indexed` over every
  pixel, so no pixel data is copied into Elixir.

  It is the shared first step of `Image.Palette.extract/2`,
  `Image.k_means/2` and `Image.reduce_colors/2`.

  """

  import Bitwise, only: [<<<: 2, >>>: 2, &&&: 2]

  alias Vix.Vips.Image, as: Vimage

  alias Image.Vips.Image, as: VipsImage
  alias Image.Vips.Operation

  @bits 5
  @shift 8 - @bits
  @levels 1 <<< @bits
  @bin_count @levels * @levels * @levels
  @alpha_threshold 128

  @typedoc "An Oklab colour as an `{l, a, b}` tuple."
  @type oklab :: {float(), float(), float()}

  @typedoc """
  A bin: its index, the Oklab colour of its mean and its pixel count.
  """
  @type bin :: {non_neg_integer(), oklab(), pos_integer()}

  @typedoc """
  A binned image: its occupied bins and the number of pixels binned.
  """
  @type t :: %{bins: [bin()], pixels: non_neg_integer()}

  @doc """
  Bins the colours of an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, %{bins: bins, pixels: count}}` where `bins` is a list of
    `{index, {l, a, b}, weight}` tuples, one for each occupied bin,
    and `count` is the number of pixels binned. Pixels whose alpha is
    below 128 are not binned, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(4, 4, color: [255, 0, 0])
      iex> {:ok, %{bins: [{index, {l, _a, _b}, 16}], pixels: 16}} =
      ...>   Image.ColorHistogram.from_image(image)
      iex> {index, Float.round(l, 3)}
      {31744, 0.628}

  """
  @spec from_image(image :: Vimage.t()) :: {:ok, t()} | {:error, Image.error()}
  def from_image(%Vimage{} = image) do
    with {:ok, srgb} <- srgb_u8(image),
         {:ok, index} <- bin_index(srgb),
         {:ok, values} <- weighted_values(srgb),
         {:ok, sums} <- Operation.hist_find_indexed(values, index, combine: :VIPS_COMBINE_SUM),
         {:ok, binary} <- VipsImage.write_to_binary(sums) do
      bins = decode_sums(binary, 0, [])
      {:ok, %{bins: bins, pixels: pixel_count(bins)}}
    end
  end

  @doc """
  Returns the weighted Oklab points of a binned image, in the form
  `Color.Palette.KMeans.fit/3` takes.

  ### Arguments

  * `histogram` is the map returned by `from_image/1`.

  ### Returns

  * a list of `{{l, a, b}, weight}` tuples.

  ### Example

      iex> image = Image.new!(2, 2, color: [255, 255, 255])
      iex> {:ok, histogram} = Image.ColorHistogram.from_image(image)
      iex> [{{l, _a, _b}, 4}] = Image.ColorHistogram.points(histogram)
      iex> Float.round(l, 3)
      1.0

  """
  @spec points(t()) :: [{oklab(), pos_integer()}]
  def points(%{bins: bins}) do
    Enum.map(bins, fn {_index, oklab, count} -> {oklab, count} end)
  end

  @doc """
  Clusters the bins of a binned image with
  `Color.Palette.KMeans.fit/3`.

  ### Arguments

  * `histogram` is the map returned by `from_image/1`.

  * `k` is the largest number of clusters to return.

  * `options` is a keyword list of options passed to
    `Color.Palette.KMeans.fit/3`.

  * `operation` is the name of the calling operation, recorded in an
    error.

  ### Returns

  * `{:ok, clusters}` where `clusters` is a list of
    `%{centroid: {l, a, b}, mass: mass}` maps, heaviest first, or

  * `{:error, %Image.Error{}}` whose `:reason` is the reason
    `Color.Palette.KMeans.fit/3` returned.

  ### Example

      iex> image = Image.new!(2, 2, color: [0, 0, 0])
      iex> {:ok, histogram} = Image.ColorHistogram.from_image(image)
      iex> {:ok, [%{mass: 4.0}]} = Image.ColorHistogram.fit(histogram, 3, [], :k_means)
      iex> {:error, %Image.Error{reason: :unknown_option}} =
      ...>   Image.ColorHistogram.fit(histogram, 3, [iterations: 5], :k_means)

  """
  @spec fit(t(), pos_integer(), Keyword.t(), atom()) ::
          {:ok, [Color.Palette.KMeans.cluster()]} | {:error, Image.error()}
  def fit(histogram, k, options, operation) do
    case Color.Palette.KMeans.fit(points(histogram), k, options) do
      {:ok, clusters} ->
        {:ok, clusters}

      {:error, %Color.PaletteError{reason: reason} = error} ->
        {:error,
         %Image.Error{
           reason: reason,
           operation: operation,
           message: Exception.message(error)
         }}
    end
  end

  @doc """
  Returns the bin index image of an image: a one-band `{:u, 16}`
  image whose every pixel is the index of the bin its colour falls
  in, as used by `from_image/1`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, index_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(2, 2, color: [0, 0, 255])
      iex> {:ok, index} = Image.ColorHistogram.index_image(image)
      iex> {Image.bands(index), Image.band_format(index), Image.get_pixel!(index, 0, 0)}
      {1, {:u, 16}, [31]}

  """
  @spec index_image(image :: Vimage.t()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def index_image(%Vimage{} = image) do
    with {:ok, srgb} <- srgb_u8(image) do
      bin_index(srgb)
    end
  end

  @doc """
  Returns the number of bins.

  ### Returns

  * the number of bins as a positive integer.

  ### Example

      iex> Image.ColorHistogram.bin_count()
      32768

  """
  @spec bin_count() :: pos_integer()
  def bin_count do
    @bin_count
  end

  @doc """
  Returns the sRGB colour at the centre of a bin.

  ### Arguments

  * `index` is a bin index from 0 to `bin_count() - 1`.

  ### Returns

  * an `{r, g, b}` tuple of numbers from 0 to 255.

  ### Example

      iex> Image.ColorHistogram.bin_centre(0)
      {3.5, 3.5, 3.5}

  """
  @spec bin_centre(non_neg_integer()) :: {float(), float(), float()}
  def bin_centre(index) when is_integer(index) and index >= 0 and index < @bin_count do
    mask = @levels - 1
    width = 1 <<< @shift
    half = (width - 1) / 2

    {(index >>> (2 * @bits) &&& mask) * width + half, (index >>> @bits &&& mask) * width + half,
     (index &&& mask) * width + half}
  end

  @doc """
  Converts an sRGB colour with channels from 0 to 255 to Oklab.

  ### Arguments

  * `rgb` is an `{r, g, b}` tuple of numbers from 0 to 255.

  ### Returns

  * an `{l, a, b}` Oklab tuple.

  ### Example

      iex> {l, a, b} = Image.ColorHistogram.to_oklab({255, 0, 0})
      iex> {Float.round(l, 3), Float.round(a, 3), Float.round(b, 3)}
      {0.628, 0.225, 0.126}

  """
  @spec to_oklab({number(), number(), number()}) :: oklab()
  def to_oklab({r, g, b}) when is_number(r) and is_number(g) and is_number(b) do
    srgb = %Color.SRGB{r: r / 255, g: g / 255, b: b / 255}

    # Both conversions are arithmetic on the struct's numbers and always
    # return `{:ok, color}`, so these matches cannot fail.
    {:ok, xyz} = Color.SRGB.to_xyz(srgb)
    {:ok, %Color.Oklab{l: l, a: a, b: b}} = Color.Oklab.from_xyz(xyz)
    {l, a, b}
  end

  @doc """
  Converts an Oklab colour to sRGB channels from 0 to 255, mapping
  it into the sRGB gamut first.

  ### Arguments

  * `oklab` is an `{l, a, b}` Oklab tuple.

  ### Returns

  * an `[r, g, b]` list of integers from 0 to 255.

  ### Example

      iex> Image.ColorHistogram.to_srgb({1.0, 0.0, 0.0})
      [255, 255, 255]

  """
  @spec to_srgb(oklab()) :: [0..255]
  def to_srgb({l, a, b} = oklab) when is_number(l) and is_number(a) and is_number(b) do
    oklab
    |> to_srgb_color()
    |> Color.SRGB.scale255()
    |> Tuple.to_list()
    |> Enum.map(&clamp_channel/1)
  end

  @doc """
  Converts an Oklab colour to a `Color.SRGB` struct, mapping it into
  the sRGB gamut first.

  ### Arguments

  * `oklab` is an `{l, a, b}` Oklab tuple.

  ### Returns

  * a `t:Color.SRGB.t/0`. A colour that cannot be gamut mapped is
    returned as mid grey.

  ### Example

      iex> %Color.SRGB{r: r} = Image.ColorHistogram.to_srgb_color({1.0, 0.0, 0.0})
      iex> Float.round(r, 3)
      1.0

  """
  @spec to_srgb_color(oklab()) :: Color.SRGB.t()
  def to_srgb_color({l, a, b}) when is_number(l) and is_number(a) and is_number(b) do
    case Color.Gamut.to_gamut(%Color.Oklab{l: l, a: a, b: b}, :SRGB) do
      {:ok, %Color.SRGB{} = srgb} -> srgb
      _other -> %Color.SRGB{r: 0.5, g: 0.5, b: 0.5}
    end
  end

  # The sRGB image keeps its alpha band, when it has one, as the fourth
  # band. Any further bands are dropped.
  defp srgb_u8(image) do
    with {:ok, srgb} <- Image.to_colorspace(image, :srgb),
         {:ok, srgb} <- first_bands(srgb, min(Image.bands(srgb), 4)) do
      to_u8(srgb)
    end
  end

  defp first_bands(image, bands) do
    if Image.bands(image) == bands do
      {:ok, image}
    else
      Operation.extract_band(image, 0, n: bands)
    end
  end

  defp to_u8(image) do
    if Image.band_format(image) == {:u, 8} do
      {:ok, image}
    else
      Operation.cast(image, :VIPS_FORMAT_UCHAR)
    end
  end

  # index = (r >> 3) << 10 | (g >> 3) << 5 | b >> 3, as one ushort band.
  defp bin_index(srgb) do
    with {:ok, rgb} <- Operation.extract_band(srgb, 0, n: 3),
         {:ok, shifted} <-
           Operation.boolean_const(rgb, :VIPS_OPERATION_BOOLEAN_RSHIFT, [@shift * 1.0]),
         {:ok, scaled} <-
           Operation.linear(shifted, [@levels * @levels * 1.0, @levels * 1.0, 1.0], [0.0, 0.0, 0.0]),
         {:ok, [red, green, blue]} <- split(scaled),
         {:ok, index} <- Operation.sum([red, green, blue]) do
      Operation.cast(index, :VIPS_FORMAT_USHORT)
    end
  end

  defp split(image) do
    {:ok, Image.split_bands(image)}
  end

  # [r·m, g·m, b·m, m] where m is 1 for a pixel that is binned and 0
  # for one whose alpha is below the threshold, so the sums per bin are
  # the channel sums and the pixel count of the binned pixels alone.
  defp weighted_values(srgb) do
    case Image.bands(srgb) do
      3 ->
        Operation.bandjoin_const(srgb, [1.0])

      4 ->
        with {:ok, rgb} <- Operation.extract_band(srgb, 0, n: 3),
             {:ok, alpha} <- Operation.extract_band(srgb, 3),
             {:ok, opaque} <-
               Operation.relational_const(alpha, :VIPS_OPERATION_RELATIONAL_MOREEQ, [
                 @alpha_threshold * 1.0
               ]),
             {:ok, mask} <- Operation.linear(opaque, [1 / 255], [0.0]),
             {:ok, weighted} <- Operation.multiply(rgb, mask) do
          Operation.bandjoin([weighted, mask])
        end
    end
  end

  # The sums image is one row of `[sum_r, sum_g, sum_b, count]` doubles,
  # as wide as the largest bin index present plus one.
  defp decode_sums(
         <<_r::float-64-native, _g::float-64-native, _b::float-64-native, count::float-64-native,
           rest::binary>>,
         index,
         bins
       )
       when count < 1 do
    decode_sums(rest, index + 1, bins)
  end

  defp decode_sums(
         <<r::float-64-native, g::float-64-native, b::float-64-native, count::float-64-native,
           rest::binary>>,
         index,
         bins
       ) do
    pixels = round(count)
    bin = {index, to_oklab({r / count, g / count, b / count}), pixels}
    decode_sums(rest, index + 1, [bin | bins])
  end

  defp decode_sums(<<>>, _index, bins) do
    Enum.reverse(bins)
  end

  defp pixel_count(bins) do
    Enum.reduce(bins, 0, fn {_index, _oklab, count}, total -> total + count end)
  end

  defp clamp_channel(value) do
    value
    |> round()
    |> max(0)
    |> min(255)
  end
end
