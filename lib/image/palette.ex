defmodule Image.Palette do
  @moduledoc """
  Extracts a small representative colour palette from an image.

  The pipeline is the one described in Amanda Hinton's
  [palette post](https://amandahinton.com/blog/creating-a-color-palette-from-an-image),
  adapted for `:image`:

    1. **Resize** the image so its longest side is `:longest_dim`
       pixels (default 300).
    2. **Bin** the sRGB pixels into a colour histogram with
       `Image.ColorHistogram.from_image/1`, skipping pixels whose
       alpha is below 128. Each bin keeps its pixel count and the
       Oklab colour of its mean.
    3. **Cluster** the bins in Oklab with
       `Color.Palette.KMeans.fit/3`, weighting each bin by its
       pixel count and the chromatic axes twice as much as
       lightness.
    4. **Phantom guard**: drop low-mass low-chroma clusters
       (default `< 2.5%` of total mass *and* centroid chroma
       `< 0.05`) so small pockets of near-grey pixels can't
       claim a palette slot.
    5. **Merge near-duplicate clusters** via
       `Color.Palette.Cluster.merge_until/3`.
    6. **Pick a representative** sRGB swatch per surviving
       cluster via `Color.Palette.Cluster.representative/2`.
    7. **Sort** the result with `Color.Palette.sort/2` so the
       output reads as a perceptual rainbow.

  The clustering and rep-selection primitives live in
  [`Color.Palette.Cluster`](https://hexdocs.pm/color/Color.Palette.Cluster.html)
  so the algorithm doesn't drift between this library and
  other callers (e.g. `Color.Palette.Summarize`).

  ## Determinism

  The same image and options always give the same palette. The
  `:seed` option selects a different, equally valid, starting point
  for the clustering.

  """

  alias Vix.Vips.Image, as: Vimage
  alias Color.Palette.Cluster
  alias Image.ColorHistogram

  @default_k 14
  @default_final 5
  @default_longest_dim 300
  @default_ab_weight 2.0
  @default_phantom_min_mass 0.025
  @default_phantom_max_chroma 0.05
  @default_rep_chroma_threshold 0.03
  @default_sort :hue_lightness
  @positive_integer_options [:k, :final, :longest_dim]

  @doc """
  Extracts a representative colour palette from an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:final` is the maximum number of swatches in the output.
    Default `#{@default_final}`. The output may be shorter
    after the phantom guard or if the input image has very
    few distinct colours.

  * `:k` is the number of K-means clusters used internally
    before the merge / phantom-guard passes. Default
    `#{@default_k}`. Must satisfy `k >= final`.

  * `:longest_dim` is the pre-clustering resize target. The
    image is thumbnailed so its longest side is this many
    pixels. Default `#{@default_longest_dim}`.

  * `:ab_weight` is the multiplier on the chromatic axes
    `(a, b)` in the Oklab distance metric, relative to
    lightness `L`. Default `#{@default_ab_weight}`. Used both
    during K-means and during merge / rep-selection.

  * `:phantom_min_mass` is the fraction of total pixel mass
    below which a cluster is "phantom"-eligible. Default
    `#{@default_phantom_min_mass}`.

  * `:phantom_max_chroma` is the Oklch chroma below which a
    phantom-eligible cluster is dropped. Default
    `#{@default_phantom_max_chroma}`.

  * `:rep_chroma_threshold` is forwarded to
    `Color.Palette.Cluster.representative/2`. Default
    `#{@default_rep_chroma_threshold}`.

  * `:sort` selects the post-extraction sort strategy. One of
    the strategies listed by `Color.Palette.Sort.strategies/0`,
    or `false` to skip sorting and return clusters in K-means
    order. Default `#{inspect(@default_sort)}`.

  * `:seed` is an integer that seeds the choice of the initial
    K-means centroids. Default `0`.

  ### Returns

  * `{:ok, [%Color.SRGB{}, ...]}` on success — a list of at
    most `:final` representative swatches, or

  * `{:error, %Image.Error{}}` when an option is invalid, the image
    has no opaque pixels or it cannot be converted to sRGB.

  ### Example

      iex> {:ok, image} = Image.open("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> {:ok, palette} = Image.Palette.extract(image)
      iex> length(palette) <= 5
      true
      iex> Enum.all?(palette, &match?(%Color.SRGB{}, &1))
      true

  """
  @doc subject: "Clusters", since: "0.67.0"
  @spec extract(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, [Color.SRGB.t()]} | {:error, Image.error()}
  def extract(%Vimage{} = image, options \\ []) do
    with {:ok, options} <- validate_options(options),
         {:ok, histogram} <- histogram(image, options[:longest_dim]),
         {:ok, options} <- clamp_k_to_pixel_count(options, histogram.pixels),
         {:ok, centroids} <-
           ColorHistogram.fit(histogram, options[:k], fit_options(options), :palette) do
      swatches =
        centroids
        |> Enum.map(&to_cluster/1)
        |> post_process(histogram.pixels, options)
        |> Enum.map(&Cluster.representative(&1, rep_options(options)))
        |> maybe_sort(options[:sort])

      {:ok, swatches}
    end
  end

  @doc """
  Same as `extract/2` but raises on error.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See `extract/2`
    for the options.

  ### Returns

  * a list of `t:Color.SRGB.t/0` colors, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> palette = Image.Palette.extract!(image)
      iex> length(palette) <= 5
      true

  """
  @doc subject: "Clusters", since: "0.67.0"
  @spec extract!(image :: Vimage.t(), options :: Keyword.t()) :: [Color.SRGB.t()]
  def extract!(%Vimage{} = image, options \\ []) do
    case extract(image, options) do
      {:ok, palette} -> palette
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # ---- option handling --------------------------------------------------

  defp put_defaults(options) do
    options
    |> Keyword.put_new(:k, @default_k)
    |> Keyword.put_new(:final, @default_final)
    |> Keyword.put_new(:longest_dim, @default_longest_dim)
    |> Keyword.put_new(:ab_weight, @default_ab_weight)
    |> Keyword.put_new(:phantom_min_mass, @default_phantom_min_mass)
    |> Keyword.put_new(:phantom_max_chroma, @default_phantom_max_chroma)
    |> Keyword.put_new(:rep_chroma_threshold, @default_rep_chroma_threshold)
    |> Keyword.put_new(:sort, @default_sort)
  end

  defp validate_options(options) do
    options = put_defaults(options)

    invalid =
      Enum.find(@positive_integer_options, fn key ->
        value = options[key]
        not (is_integer(value) and value >= 1)
      end)

    sort = options[:sort]

    cond do
      invalid ->
        {:error,
         palette_error(
           :invalid_option,
           {invalid, options[invalid]},
           "#{inspect(invalid)} must be a positive integer. Found #{inspect(options[invalid])}"
         )}

      not (sort in [false, nil] or sort in Color.Palette.Sort.strategies()) ->
        {:error,
         palette_error(
           :invalid_option,
           {:sort, sort},
           ":sort must be one of #{inspect(Color.Palette.Sort.strategies())} or false. " <>
             "Found #{inspect(sort)}"
         )}

      true ->
        {:ok, options}
    end
  end

  # K-means requires at least as many samples as clusters. An image
  # with fewer opaque pixels than :k has its cluster count clamped;
  # an image with no opaque pixels at all cannot produce a palette.
  defp clamp_k_to_pixel_count(_options, 0) do
    {:error,
     palette_error(
       :no_opaque_pixels,
       nil,
       "Image has no opaque pixels from which to extract a palette"
     )}
  end

  defp clamp_k_to_pixel_count(options, total_mass) do
    k = min(options[:k], total_mass)

    options =
      options
      |> Keyword.put(:k, k)
      |> Keyword.put(:final, min(options[:final], k))

    {:ok, options}
  end

  defp palette_error(reason, value, message) do
    %Image.Error{reason: reason, operation: :palette, value: value, message: message}
  end

  defp fit_options(options) do
    options
    |> Keyword.take([:seed])
    |> Keyword.put(:ab_weight, Keyword.fetch!(options, :ab_weight))
  end

  defp rep_options(options) do
    [
      ab_weight: Keyword.fetch!(options, :ab_weight),
      rep_chroma_threshold: Keyword.fetch!(options, :rep_chroma_threshold)
    ]
  end

  defp maybe_sort(swatches, false) do
    swatches
  end

  defp maybe_sort(swatches, nil) do
    swatches
  end

  defp maybe_sort(swatches, strategy) when is_atom(strategy) do
    Color.Palette.sort(swatches, strategy: strategy)
  end

  # ---- histogram and clusters ------------------------------------------

  defp histogram(image, longest_dim) do
    with {:ok, resized} <- resize_image(image, longest_dim) do
      ColorHistogram.from_image(resized)
    end
  end

  defp resize_image(image, longest_dim) do
    longest = max(Image.width(image), Image.height(image))

    if longest <= longest_dim do
      {:ok, image}
    else
      Image.thumbnail(image, longest_dim)
    end
  end

  # Wrap each centroid as a `Color.Palette.Cluster` map whose single
  # member is the centroid itself. With K-means in Oklab the centroid
  # is already the perceptually best summary of its pixels, and
  # `representative/2`'s mass-weighted-chroma rule is a no-op with one
  # member.
  defp to_cluster(%{centroid: {l, a, b} = centroid, mass: mass}) do
    oklab = %Color.Oklab{l: l, a: a, b: b}

    # `from_oklab/1` is arithmetic on the struct and always returns
    # `{:ok, oklch}`, so this match cannot fail.
    {:ok, oklch} = Color.Oklch.from_oklab(oklab)
    srgb = ColorHistogram.to_srgb_color(centroid)

    member = %{output: srgb, oklab: oklab, oklch: oklch, mass: mass}
    %{centroid: centroid, mass: mass, members: [member]}
  end

  # ---- post-processing --------------------------------------------------
  #
  # Merge near-duplicates, drop phantoms, then collapse down to
  # the requested final count.
  defp post_process(clusters, total_mass, options) do
    ab_weight = options[:ab_weight]
    final = options[:final]
    phantom_min_mass = options[:phantom_min_mass]
    phantom_max_chroma = options[:phantom_max_chroma]

    clusters
    |> phantom_guard(total_mass, phantom_min_mass, phantom_max_chroma)
    |> Cluster.merge_until(final, ab_weight: ab_weight)
  end

  # Drop clusters that are simultaneously low-mass AND
  # low-chroma. The combination is the discriminator: a small
  # cluster of vivid pixels is keepable (a tiny accent), and a
  # large cluster of grey pixels is keepable (an achromatic
  # background) — but a small cluster of grey pixels is the
  # "phantom" pattern Hinton flags.
  defp phantom_guard(clusters, total_mass, min_mass_fraction, max_chroma)
       when total_mass > 0 do
    threshold_mass = min_mass_fraction * total_mass

    kept =
      Enum.reject(clusters, fn cluster ->
        {_l, a, b} = cluster.centroid
        centroid_chroma = :math.sqrt(a * a + b * b)

        cluster.mass < threshold_mass and centroid_chroma < max_chroma
      end)

    # Belt and braces: never drop *every* cluster — if the
    # filter would empty the list, return the input untouched.
    case kept do
      [] -> clusters
      [_ | _] -> kept
    end
  end

  defp phantom_guard(clusters, _total_mass, _min, _max) do
    clusters
  end
end
