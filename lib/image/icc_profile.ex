defmodule Image.ICCProfile do
  @moduledoc """
  Functions for ICC color profiles: the ones known to libvips, and the
  one embedded in an image.

  ## The profile of an image

  An embedded profile says what the pixel values of an image mean. A
  photo from a recent phone is usually in Display P3 and one from a
  camera may be in Adobe RGB, so the same values are a different color
  than in sRGB. An image without a profile is taken to be in sRGB.

  `required?/1` tells whether an image needs its profile to be shown in
  the right colors. Such a profile stays when the metadata of the image is
  removed. `Image.to_colorspace/2` converts by it, to `:srgb` for example,
  and puts the one of sRGB in its place, which the result does not need.

  Functions that put one image into another, such as `Image.compose/3`,
  use `match/3` to give the second the colors of the first.

  ## Colors given as options

  A color given as an option, such as `color: :red`, is the same color in
  every image. A name, a hex string and a list of numbers are sRGB colors,
  and a `Color` struct is in its own color space. Each is converted to the
  profile of the image, so `[200, 50, 20]` is written to a Display P3 image
  as `[184, 63, 36]`. See `Image.Pixel.to_pixel/3`.

  The numbers that `Image.get_pixel/3` and `Image.average/1` return are the
  values of the image, not an sRGB color. To use them as a color option,
  convert the image to sRGB first with `Image.to_colorspace/2`.

  A list of four inks for a CMYK image, or five numbers where it has an
  alpha band, is written as it is given. `:black` is converted by the
  profile, as a black image is, and so is usually a mix of inks: use
  `[0, 0, 0, 255]` for black ink alone.

  A few profiles, with only the newer kinds of table (`mAB` and `mBA`), are
  not used for a single color. The color is then written with the values it
  would have without the profile, which is an approximation.

  ## What "built-in" means

  libvips ships with a small set of built-in colour profile *names*
  (`:srgb`, `:cmyk`, `:p3`), plus `:none` for no profile. They are
  loaded by libvips itself on demand from its own profile collection.

  `:image` adds two RGB profiles of its own, in its `priv/icc`
  directory, built from the published primaries, white point and gamma
  of each color space:

  * `:adobe_rgb` is compatible with Adobe RGB (1998).

  * `:apple_rgb` is compatible with Apple's Generic RGB, of gamma 1.8.

  They are not the vendors' files, but convert to within about 3 of 255
  levels of them.

  Anything else (the `t:Path.t/0` form) is treated as a path to an
  `.icc` file on disk. Absolute paths are used as-is. Relative paths
  are resolved against the libvips profile search path. The path is
  validated by attempting to load it with
  `Vix.Vips.Operation.profile_load/1`.

  ## API summary

  * `inbuilt/0` returns the six built-in atoms.

  * `is_inbuilt/1` is a `defguard` for the same set.

  * `known?/1` returns `true` for any built-in *or* any loadable file
    path. Use it to validate user-supplied profile arguments.

  * `embedded/1`, `put/2` and `remove/1` read, write and remove the
    profile of an image, and never change its pixels.

  * `required?/1` returns whether the colors of an image depend on its
    profile.

  * `match/3` converts an image to the profile of another.

  """

  alias Image.GainMap
  alias Image.Vips.Image, as: VipsImage
  alias Image.Vips.MutableImage, as: VipsMutableImage
  alias Image.Vips.Operation
  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.MutableImage

  @libvips_profiles [:none, :srgb, :cmyk, :p3]

  # Profiles Image ships in `priv/icc`, built by
  # `test/support/icc_profile_builder.ex`.
  @shipped_profiles %{
    adobe_rgb: "adobe_rgb_compatible.icc",
    apple_rgb: "apple_rgb_compatible.icc"
  }

  @inbuilt @libvips_profiles ++ Map.keys(@shipped_profiles)

  @field "icc-profile-data"

  @grey_interpretations [:VIPS_INTERPRETATION_B_W, :VIPS_INTERPRETATION_GREY16]

  # The interpretations that a profile of each color space is for.
  @interpretations %{
    rgb: [:VIPS_INTERPRETATION_sRGB, :VIPS_INTERPRETATION_RGB, :VIPS_INTERPRETATION_RGB16],
    grey: @grey_interpretations,
    cmyk: [:VIPS_INTERPRETATION_CMYK]
  }

  # The bands and the interpretation of a pixel for each color space.
  @holders %{
    rgb: {3, :VIPS_INTERPRETATION_sRGB},
    grey: {1, :VIPS_INTERPRETATION_B_W},
    cmyk: {4, :VIPS_INTERPRETATION_CMYK}
  }

  # A profile whose conversion to sRGB moves no value by more than this is
  # sRGB. Profiles of sRGB move some by 1, as their curves are tables. The
  # nearest other common one, Rec. 709, moves some by 16.
  @srgb_tolerance 1

  # Dark to light, and more of the dark where the curves of profiles differ.
  @sample_levels [0, 12, 40, 90, 140, 200, 255]

  @typedoc """
  An ICC profile reference.

  * `:none` means no profile.

  * `:srgb`, `:cmyk`, and `:p3` refer to the libvips built-in
    profiles.

  * `:adobe_rgb` and `:apple_rgb` refer to the profiles Image ships,
    compatible with Adobe RGB (1998) and Apple's Generic RGB.

  * A path is any file system path. Relative paths are resolved
    against the system profile directory.

  """
  @type t :: :none | :srgb | :cmyk | :p3 | :adobe_rgb | :apple_rgb | Path.t()

  @doc """
  Guards whether a profile is one of the built-ins.

  ### Arguments

  * `profile` is any term.

  ### Returns

  * `true` when `profile` is one of `inbuilt/0`, otherwise `false`.

  """
  defguard is_inbuilt(profile) when profile in @inbuilt

  @doc """
  Returns the list of built-in profiles: those of libvips and those
  Image ships.

  ### Returns

  * a list of the built-in profile atoms.

  ### Example

      iex> Image.ICCProfile.inbuilt()
      [:none, :srgb, :cmyk, :p3, :adobe_rgb, :apple_rgb]

  """
  @spec inbuilt() :: [t()]
  def inbuilt do
    @inbuilt
  end

  @doc false
  # The name or path of a profile, given as to `known?/1`, in the form
  # libvips takes.
  @spec vips_profile(t()) :: String.t()
  def vips_profile(profile) do
    case Map.fetch(@shipped_profiles, profile) do
      {:ok, file} -> Application.app_dir(:image, ["priv", "icc", file])
      :error -> to_string(profile)
    end
  end

  @doc """
  Returns true if the given profile is known and usable.

  Built-in atoms (`:none`, `:srgb`, `:cmyk`, `:p3`, `:adobe_rgb`,
  `:apple_rgb`) always return
  true. File paths are validated by trying to load them with
  `Vix.Vips.Operation.profile_load/1`.

  ### Arguments

  * `profile` is one of the inbuilt profile atoms (`:none`,
    `:srgb`, `:cmyk` or `:p3`), or a path to an ICC profile file.

  ### Returns

  * `true` if the profile is known and usable, or

  * `false`.

  ### Examples

      iex> Image.ICCProfile.known?(:srgb)
      true

      iex> Image.ICCProfile.known?(:none)
      true

      iex> Image.ICCProfile.known?("/no/such/file.icc")
      false

  """
  @spec known?(t()) :: boolean()
  def known?(profile) when is_inbuilt(profile) do
    true
  end

  def known?(path) when is_binary(path) do
    case Image.Vips.Operation.profile_load(path) do
      {:ok, _} -> true
      _other -> false
    end
  end

  def known?(_other) do
    false
  end

  @doc """
  Returns the ICC profile embedded in an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, profile}` where `profile` is the content of the profile as a
    binary, or

  * `{:error, reason}` if the image has no profile.

  ### Examples

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, profile} = Image.ICCProfile.embedded(image)
      iex> byte_size(profile)
      560

      iex> image = Image.new!(1, 1, color: :red)
      iex> {:error, %Image.Error{reason: reason}} = Image.ICCProfile.embedded(image)
      iex> reason
      :no_icc_profile

  """
  @doc since: "1.1.0"
  @spec embedded(Vimage.t()) :: {:ok, binary()} | {:error, Image.error()}
  def embedded(%Vimage{} = image) do
    case VipsImage.header_value(image, @field) do
      {:ok, profile} when is_binary(profile) ->
        {:ok, profile}

      _no_profile ->
        {:error,
         %Image.Error{
           reason: :no_icc_profile,
           operation: :embedded,
           message: "The image has no ICC profile"
         }}
    end
  end

  @doc """
  Embeds an ICC profile in an image.

  The pixel values do not change, so the image is shown in other colors
  unless the profile is the one they are in. Use `Image.to_colorspace/3`
  to convert an image to a profile.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `profile` is the content of a profile as a binary, as returned by
    `embedded/1`.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> photo = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, profile} = Image.ICCProfile.embedded(photo)
      iex> {:ok, image} = Image.ICCProfile.put(Image.new!(1, 1, color: :red), profile)
      iex> Image.ICCProfile.embedded(image) == {:ok, profile}
      true

  """
  @doc since: "1.1.0"
  @spec put(Vimage.t(), binary()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def put(%Vimage{} = image, profile) when is_binary(profile) do
    with {:ok, pixel} <- pixel_like(image),
         {:ok, pixel} <- VipsImage.mutate(pixel, &set_field(&1, profile)) do
      Operation.insert(pixel, image, 0, 0, expand: true)
    end
  end

  defp set_field(mutable, profile) do
    VipsMutableImage.set(mutable, @field, :VipsBlob, profile)
  end

  # libvips takes each header from the first image of an operation that has it,
  # so an image inserted over a pixel with a profile gets that profile. Unlike
  # `mutate/2`, this does not decode the image into memory.
  defp pixel_like(image) do
    header = [
      interpretation: Vimage.interpretation(image),
      xres: Vimage.xres(image),
      yres: Vimage.yres(image)
    ]

    with {:ok, pixel} <- Operation.black(1, 1, bands: Vimage.bands(image)),
         {:ok, pixel} <- Operation.cast(pixel, Vimage.format(image)) do
      Operation.copy(pixel, header)
    end
  end

  @doc """
  Removes the ICC profile embedded in an image.

  The pixel values do not change, so an image that needs its profile (see
  `required?/1`) is shown in other colors without it. Convert such an
  image with `Image.to_colorspace/2` instead. The image is decoded into
  memory.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, image}`, also if the image has no profile, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> {:ok, image} = Image.ICCProfile.remove(image)
      iex> match?({:error, _no_profile}, Image.ICCProfile.embedded(image))
      true

  """
  @doc since: "1.1.0"
  @spec remove(Vimage.t()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def remove(%Vimage{} = image) do
    case embedded(image) do
      {:ok, _profile} -> VipsImage.mutate(image, &remove_field/1)
      {:error, _no_profile} -> {:ok, image}
    end
  end

  defp remove_field(mutable) do
    VipsMutableImage.remove(mutable, @field)
    :ok
  end

  @doc """
  Returns whether an image needs its embedded profile to be shown in the
  right colors.

  It does not when the profile is one of sRGB, which an image without a
  profile is taken to be in. Nor does it when the profile cannot be read,
  or is for another kind of image, such as a CMYK profile in an RGB image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `true` or `false`.

  ### Examples

  The first photo is in Adobe RGB and the second in sRGB.

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> Image.ICCProfile.required?(image)
      true

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> Image.ICCProfile.required?(image)
      false

  """
  @doc since: "1.1.0"
  @spec required?(Vimage.t()) :: boolean()
  def required?(%Vimage{} = image) do
    not is_nil(required(image))
  end

  @doc false
  # The profile an image needs, or nil.
  @spec required(Vimage.t()) :: binary() | nil
  def required(%Vimage{} = image) do
    case embedded(image) do
      {:ok, profile} -> if_required(profile, space(profile), image)
      {:error, _no_profile} -> nil
    end
  end

  @doc false
  # The same for a mutable image, whose interpretation is not known. It is taken
  # to be of the kind its profile is for when it has as many color bands.
  @spec required(MutableImage.t(), pos_integer()) :: binary() | nil
  def required(%MutableImage{} = image, color_bands) do
    case VipsMutableImage.get(image, @field) do
      {:ok, profile} when is_binary(profile) -> if_fits(profile, space(profile), color_bands)
      _no_profile -> nil
    end
  end

  defp if_fits(profile, space, color_bands)
       when {space, color_bands} in [rgb: 3, grey: 1, cmyk: 4] do
    if changes_colors?(profile, space) do
      profile
    end
  end

  defp if_fits(_profile, _space, _color_bands) do
    nil
  end

  defp embedded_or_nil(image) do
    case embedded(image) do
      {:ok, profile} -> profile
      {:error, _no_profile} -> nil
    end
  end

  defp if_required(profile, space, image) do
    if for_image?(space, image) and changes_colors?(profile, space) do
      profile
    end
  end

  @doc false
  # Whether a profile, given as to `known?/1`, is one of CMYK.
  @spec cmyk?(t()) :: boolean()
  def cmyk?(profile) do
    case Operation.profile_load(vips_profile(profile)) do
      {:ok, content} when is_binary(content) -> space(content) == :cmyk
      _other -> false
    end
  end

  defp for_image?(space, image) do
    Vimage.interpretation(image) in Map.get(@interpretations, space, [])
  end

  # The color space that the header of a profile names.
  defp space(<<_start::binary-size(16), "RGB ", _rest::binary>>) do
    :rgb
  end

  defp space(<<_start::binary-size(16), "GRAY", _rest::binary>>) do
    :grey
  end

  defp space(<<_start::binary-size(16), "CMYK", _rest::binary>>) do
    :cmyk
  end

  defp space(_profile) do
    nil
  end

  # Whether a conversion to sRGB by the profile moves any of the sample
  # colors. The name of a profile does not tell: there are many profiles of
  # sRGB, and "sRGB" is in the name of some that are not. libvips takes the
  # values to be sRGB when it cannot read a profile, so none of them moves.
  defp changes_colors?(_profile, :cmyk) do
    true
  end

  defp changes_colors?(profile, space) do
    case Color.ICC.Profile.parse(profile) do
      {:ok, parsed} -> not srgb?(parsed)
      {:error, _reason} -> match?({:ok, true}, moves_samples(profile, space))
    end
  end

  # The color library takes microseconds where a conversion by libvips takes
  # milliseconds, but it only compares a profile for RGB with that of sRGB.
  defp srgb?(%Color.ICC.Profile{colour_space: :grey} = profile) do
    Enum.all?(@sample_levels, &grey_kept?(profile, &1))
  end

  defp srgb?(profile) do
    Color.ICC.Profile.srgb?(profile)
  end

  defp grey_kept?(profile, level) do
    case Color.ICC.Profile.from_color(profile, [level, level, level]) do
      {:ok, [value]} -> abs(value * 255 - level) <= @srgb_tolerance
      _other -> false
    end
  end

  defp moves_samples(profile, space) do
    {pixels, bands, interpretation} = samples(space)
    count = div(byte_size(pixels), bands)

    with {:ok, image} <- VipsImage.new_from_binary(pixels, count, 1, bands, :VIPS_FORMAT_UCHAR),
         {:ok, image} <- Operation.copy(image, interpretation: interpretation),
         {:ok, image} <- put(image, profile),
         {:ok, converted} <- transform_to_srgb(image, 8),
         {:ok, converted} <- VipsImage.write_to_binary(converted) do
      {:ok, moved?(pixels, converted, bands)}
    end
  end

  defp samples(:grey) do
    {:binary.list_to_bin(@sample_levels), 1, :VIPS_INTERPRETATION_B_W}
  end

  defp samples(:rgb) do
    pixels =
      for red <- @sample_levels, green <- @sample_levels, blue <- @sample_levels, into: <<>> do
        <<red, green, blue>>
      end

    {pixels, 3, :VIPS_INTERPRETATION_sRGB}
  end

  # A grey level is converted to three equal ones.
  defp moved?(pixels, converted, 1) do
    greys =
      for <<grey <- pixels>>, into: <<>> do
        <<grey, grey, grey>>
      end

    moved?(greys, converted, 3)
  end

  defp moved?(pixels, converted, 3) do
    pixels
    |> :binary.bin_to_list()
    |> Enum.zip(:binary.bin_to_list(converted))
    |> Enum.any?(fn {before, later} -> abs(before - later) > @srgb_tolerance end)
  end

  defp transform_to_srgb(image, depth) do
    Operation.icc_transform(image, "srgb",
      embedded: true,
      depth: depth,
      intent: :VIPS_INTENT_RELATIVE
    )
  end

  @doc """
  Converts an image to the profile of another, so that it can be put into
  it with its colors unchanged.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `base` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:depth` is the number of bits in a band of the result, `8` or `16`,
    when `image` is converted to the profile of `base`. The default is
    `16` for a 16-bit image and `8` for any other.

  ### Notes

  * When `base` does not need its profile (see `required?/1`), it is in
    sRGB. An image that needs its own is then converted to sRGB, and any
    other is returned as it is.

  * A color image is not made grey to match a grey `base`. It is converted
    to sRGB.

  * The gain map of an UltraHDR image is removed when the image is
    converted. See the [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> base = Image.open!("./test/support/images/Kip_small.jpg")
      iex> image = Image.new!(1, 1, color: [200, 50, 20])
      iex> {:ok, matched} = Image.ICCProfile.match(image, base)
      iex> Image.ICCProfile.embedded(matched) == Image.ICCProfile.embedded(base)
      true
      iex> Image.get_pixel(matched, 0, 0)
      {:ok, [172, 53, 28]}

  """
  @doc since: "1.1.0"
  @spec match(Vimage.t(), Vimage.t(), depth: 8 | 16) ::
          {:ok, Vimage.t()} | {:error, Image.error()}
  def match(%Vimage{} = image, %Vimage{} = base, options \\ []) do
    depth = Keyword.get(options, :depth, depth(image))

    if depth in [8, 16] do
      match_profile(image, required(base), depth)
    else
      {:error,
       %Image.Error{
         message: ":depth must be 8 or 16",
         reason: :invalid_option,
         operation: :match,
         value: {:depth, depth}
       }}
    end
  end

  defp match_profile(image, nil, _depth) do
    to_srgb(image)
  end

  defp match_profile(image, profile, depth) do
    cond do
      embedded(image) == {:ok, profile} and depth(image) == depth and
          for_image?(space(profile), image) ->
        {:ok, image}

      space(profile) == :grey and not grey?(image) ->
        to_srgb(image)

      true ->
        export(image, profile, depth)
    end
  end

  @doc false
  # Converts an image to a profile, at 8 or 16 bits.
  @spec export(Vimage.t(), binary(), 8 | 16) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def export(%Vimage{} = image, profile, depth) do
    with {:ok, xyz} <- to_xyz(image),
         {:ok, tagged} <- put(xyz, profile) do
      tagged
      |> Operation.icc_export(
        pcs: :VIPS_PCS_XYZ,
        depth: depth,
        intent: :VIPS_INTENT_RELATIVE
      )
      |> GainMap.drop()
    end
  end

  @doc false
  # The values in a profile, at 8 or 16 bits, of a color that `Color.new/1`
  # takes. The color library does not read a profile that has only `mAB` and
  # `mBA` tables.
  @spec encode(binary(), Color.input(), 8 | 16) ::
          {:ok, [non_neg_integer()]} | {:error, Exception.t()}
  def encode(profile, color, depth) do
    with {:ok, parsed} <- Color.ICC.Profile.parse(profile),
         {:ok, values} <- Color.ICC.Profile.from_color(parsed, color) do
      {:ok, Enum.map(values, &round(&1 * max_value(depth)))}
    end
  end

  defp max_value(8) do
    255
  end

  defp max_value(16) do
    65_535
  end

  @doc false
  # Converts images that are to become one image to the colors of the first.
  # The result has the colors of the first image and the bands of the one with
  # the most, so a profile for CMYK, or for grey when an image is in color,
  # does not fit it and the first is converted to sRGB.
  @spec match_all([Vimage.t(), ...]) :: {:ok, [Vimage.t(), ...]} | {:error, Image.error()}
  def match_all([base | rest] = images) do
    colors = {embedded_or_nil(base), Vimage.interpretation(base)}

    if Enum.all?(rest, &({embedded_or_nil(&1), Vimage.interpretation(&1)} == colors)) do
      {:ok, images}
    else
      with {:ok, base} <- shared_base(base, rest),
           {:ok, matched} <- match_each(rest, base) do
        {:ok, [base | matched]}
      end
    end
  end

  defp shared_base(base, rest) do
    if rgb?(base) or (grey?(base) and Enum.all?(rest, &grey?/1)) do
      {:ok, base}
    else
      to_srgb(base)
    end
  end

  defp match_each(images, base) do
    matched =
      Enum.reduce_while(images, [], fn image, matched ->
        case match(image, base) do
          {:ok, image} -> {:cont, [image | matched]}
          {:error, _reason} = error -> {:halt, error}
        end
      end)

    if is_list(matched) do
      {:ok, Enum.reverse(matched)}
    else
      matched
    end
  end

  @doc false
  # Embeds the profile of one image, if it has any, in another.
  @spec copy(Vimage.t(), Vimage.t()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def copy(%Vimage{} = image, %Vimage{} = source) do
    case embedded(source) do
      {:ok, profile} -> put(image, profile)
      {:error, _no_profile} -> {:ok, image}
    end
  end

  @doc false
  # An image of one pixel, of the kind a profile is for, that has the profile.
  @spec holder(binary()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def holder(profile) when is_binary(profile) do
    {bands, interpretation} = Map.get(@holders, space(profile), @holders.rgb)

    with {:ok, pixel} <- Operation.black(1, 1, bands: bands),
         {:ok, pixel} <- Operation.copy(pixel, interpretation: interpretation) do
      put(pixel, profile)
    end
  end

  @doc false
  # Replaces a profile for CMYK in an image that is not, such as the sRGB image
  # that composing over a CMYK image gives, with the one of sRGB.
  @spec replace_cmyk(Vimage.t()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def replace_cmyk(%Vimage{} = image) do
    profile = embedded_or_nil(image)

    if space(profile) == :cmyk and not for_image?(:cmyk, image) do
      put_srgb(image)
    else
      {:ok, image}
    end
  end

  @doc false
  # Converts an image to sRGB if it needs its profile, at the same depth, and
  # a grey image to the grey of sRGB.
  @spec to_srgb(Vimage.t()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def to_srgb(%Vimage{} = image) do
    if required?(image) do
      Image.to_colorspace(image, srgb_colorspace(grey?(image), depth(image)))
    else
      {:ok, image}
    end
  end

  defp srgb_colorspace(true, 8) do
    :bw
  end

  defp srgb_colorspace(true, 16) do
    :grey16
  end

  defp srgb_colorspace(false, 8) do
    :srgb
  end

  defp srgb_colorspace(false, 16) do
    :rgb16
  end

  @doc false
  # Converts an image in CMYK, or one that needs its profile, to another
  # interpretation. The result has the profile of sRGB, so that it is not taken
  # to be in the one it had when it is converted again, except in CMYK, where
  # libvips embeds the profile it converted to.
  @spec convert(Vimage.t(), atom()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def convert(%Vimage{} = image, interpretation) do
    if Vimage.interpretation(image) == :VIPS_INTERPRETATION_CMYK do
      with {:ok, converted} <- Operation.colourspace(image, interpretation) do
        put_srgb(converted)
      end
    else
      convert_by_profile(image, interpretation)
    end
  end

  defp convert_by_profile(image, :VIPS_INTERPRETATION_sRGB) do
    transform_to_srgb(image, 8)
  end

  defp convert_by_profile(image, :VIPS_INTERPRETATION_RGB16) do
    transform_to_srgb(image, 16)
  end

  # Colors outside sRGB are kept in an interpretation that can hold them, as
  # XYZ can.
  defp convert_by_profile(image, interpretation) do
    with {:ok, xyz} <- to_xyz(image),
         {:ok, xyz} <- put_srgb(xyz) do
      Operation.colourspace(xyz, interpretation)
    end
  end

  defp put_srgb(image) do
    with {:ok, profile} <- Operation.profile_load("srgb") do
      put(image, profile)
    end
  end

  # libvips converts CMYK by the profile of the image, and takes RGB and grey
  # to be sRGB whatever their profile is.
  defp to_xyz(image) do
    if required?(image) do
      Operation.icc_import(image,
        embedded: true,
        pcs: :VIPS_PCS_XYZ,
        intent: :VIPS_INTENT_RELATIVE
      )
    else
      Operation.colourspace(image, :VIPS_INTERPRETATION_XYZ)
    end
  end

  defp rgb?(image) do
    for_image?(:rgb, image)
  end

  defp grey?(image) do
    Vimage.interpretation(image) in @grey_interpretations
  end

  defp depth(image) do
    if Vimage.format(image) == :VIPS_FORMAT_USHORT do
      16
    else
      8
    end
  end
end
