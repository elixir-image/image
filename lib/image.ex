defmodule Image do
  @moduledoc """
  `Image` is based upon the fabulous
  [vix](https://hex.pm/packages/vix) library that provides a [libvips](https://www.libvips.org)
  wrapper for Elixir.

  `Image` is intended to provide well-documented common image processing functions in
  an idiomatic Elixir functional style as a layer above the very comprehensive set
  of functions in Vix and libvips.

  In a very simple image resizing
  [benchmark](https://github.com/kipcole9/image/blob/main/bench/image_resize.exs),
  `Image` is approximately 2 to 3 times faster than `Mogrify` and uses about 5 times
  less memory.

  """

  alias Image.Vips.Operation
  alias Vix.Vips.MutableImage
  alias Image.Vips.MutableImage, as: VipsMutableImage
  alias Image.Vips.Image, as: VipsImage
  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.Interpolate

  alias Image.{
    Exif,
    Iptc,
    Xmp,
    Complex,
    Options,
    Pixel,
    Interpretation,
    BlendMode,
    BandFormat,
    GainMap,
    ICCProfile,
    EmbeddedPreview
  }

  alias Image.Options.{Resize, Thumbnail, Compose, Open, ChromaKey}
  alias Image.Math
  alias Image.Draw
  alias Image.ShiftColor

  @typedoc """
  THe structure of an image returned from `Kino.Input.read/1`
  when the input field is a `Kino.Input.image/1` type.
  """
  @type kino_image :: %{
          required(:file_ref) => {:file, binary()} | binary(),
          required(:format) => :rgb | :png,
          optional(:width) => pos_integer(),
          optional(:height) => pos_integer()
        }

  @typedoc """
  A difference hash of an image, as returned by `Image.dhash/2`.

  The hash is 64 bits long by default. It is a binary when its
  length is a multiple of 8 bits and a bitstring otherwise.

  Useful for comparing the similarity of
  two images. See `Image.hamming_distance/3`.
  """
  @type image_hash :: bitstring()

  @typedoc """
  The valid sources of image data when opening an
  image.
  """
  @type image_data :: Path.t() | File.Stream.t() | binary() | Enumerable.t()

  @typedoc """
  Represents either an image or a color value used to fill a new
  image. The colour form accepts everything `Image.Pixel.to_pixel/3`
  understands plus a bare numeric value (treated as a uniform grey).
  """
  @type image_or_color :: Vimage.t() | Pixel.t() | number()

  @typedoc """
  The valid rendering intent values. For all
  functions that take an optional intent
  parameter the default is `:perceptual`.

  ## Perceptual Intent

  Perceptual rendering is used to process photographic
  type images. This intent processes the colors so that
  the output reproduction is pleasing. This process
  tends to change the color from the original, so no
  guarantee the reproduction will be accurate against
  the original.

  ## Relative Intent

  Relative colorimetric changes all the colours out
  of gamut to the nearest colour in gamut, so many
  colours change to the same one. It DOES NOT change
  colours in gamut. Perceptual changes ALL the colours
  in the image in a proportional way so that they lie
  in the output device gamut.

  ## Saturation Intent

  Saturation moves in-gamut colors toward the edge of the
  destination gamut for maximum saturation and impact.
  This intent will make an image more colorful by using
  the full gamut of the destination device. This intent
  cares not for the genuine representation of color.

  ## Absolute Intent

  Absolute rendering attempts to reproduce all
  colors numerically (destination = source). This
  can cause unexpected results if the source gamut is
  larger than the destination.

  """
  @type render_intent :: :perceptual | :relative | :saturation | :absolute

  @typedoc """
  The error half of every `{:ok, _} | {:error, _}` tuple returned by
  this library is an `Image.Error` struct. The struct carries a
  structured `:reason` (atom or `{atom, value}` tuple), an optional
  `:operation`, `:path`, and `:value`, plus a derived `:message`.

  See `Image.Error` for the full set of reason atoms and the pattern
  for matching on them.

  """
  @type error :: Image.Error.t()

  @typedoc """
  A pixel is represented as a list of number values or
  a single number (which is then assumed to be the value
  for all bands).

  The number of list elements is determined by
  the colorspace interpretations. For example:

  * `RGB` colorspace would be represented by
    a list of three floats like `[0.0, 0,0, 0.0]` for black.

  * `CMYK` colorspace would be represented by a
    list of four floats.

  * A `PNG` image can be in any appropriate
    colorspace but may also have an `alpha` band
    and therefore have three, four or five floats
    in a list to represent the pixel.

  """
  @type pixel :: [number()] | number()

  @typedoc """
  Representation of a coordinate in an image.

  The first number is the displacement on the
  x-axis (starting at 0 from the left) and the
  second number is the displacement on the
  y-axis (starting at 0 from the top).

  """
  @type point :: {x :: non_neg_integer(), y :: non_neg_integer()}

  @typedoc """
  The bounding box returned by find_time/2

  """
  @type bounding_box ::
          {left :: non_neg_integer(), top :: non_neg_integer(), width :: non_neg_integer(),
           height :: non_neg_integer()}

  @typedoc """
  Image orientation.

  """
  @type aspect :: :landscape | :portrait | :square

  @typedoc """
  An image bounding box being a four element list
  of 2-tuples representing the points of a rectangle
  in the order top left -> top right -> bottom right ->
  bottom left.

  """
  @type quadrilateral :: [{x :: non_neg_integer(), y :: non_neg_integer()}, ...]

  @typedoc """
  The data type of the image, using the same
  type definitions as `t:Nx.Type.t/0`.
  """
  @type format :: {:u | :s | :f | :c | :bf, 8 | 16 | 32 | 64 | 128}

  @typedoc """
  The x location of the left edge of a box on an image,
  as used by `Image.crop/5`. It is either a non-negative
  integer number of pixels from the left edge of the image,
  a negative integer that places the right edge of the box
  that many pixels in from the right edge of the image (so
  `-1` leaves a one pixel gap), a float in the range
  `-1.0..1.0` that is the same measured as a fraction of
  the image width, or one of the symbolic references
  `:left`, `:center` and `:right`.

  """
  @type x_location :: integer() | float() | :left | :center | :right

  @typedoc """
  The y location of the top edge of a box on an image,
  as used by `Image.crop/5`. It is either a non-negative
  integer number of pixels from the top edge of the image,
  a negative integer that places the bottom edge of the box
  that many pixels in from the bottom edge of the image (so
  `-1` leaves a one pixel gap), a float in the range
  `-1.0..1.0` that is the same measured as a fraction of
  the image height, or one of the symbolic references
  `:top`, `:middle` and `:bottom`.

  """
  @type y_location :: integer() | float() | :top | :middle | :bottom

  @typedoc """
  A list of images or images with placement options used in
  Image.compose/2.

  """
  @type composition_list :: [composition, ...]

  @typedoc """
  A composition can be a simple image, or an image with
  associated composition options.

  """
  @type composition :: Vimage.t() | {Vimage.t(), Options.Compose.t()}

  # Default radius of rounded corners
  @default_round_corner_radius 50

  # Default squircle corner radius, as a percentage of the shorter side,
  # and the default superellipse exponent of each corner. Together they
  # come closest to the Apple icon shape; see Image.squircle/2.
  @default_squircle_radius_percent 46.2
  @default_squircle_exponent 3

  # When pixelating an image resize to this scale
  # the scale up by the inverse using nearest_neighbour
  # scaling
  @pixelate_scale 0.05

  # The samples along a side of a block in `pixelate/2`, at least, and the
  # most times a pixel is repeated to reach them, which bounds the time taken
  # for blocks of a few pixels.
  @block_samples 64
  @max_pixel_repeats 8

  # In pixels: far more than the rounding of a position, and less than the
  # distance between any two positions that matter. See `repeat_pixels/3`.
  @pixel_nudge 1.0e-6

  # The default sigma applied to a gaussian blur.
  # Used by blur/3 and feather/2
  @default_blur_sigma Options.Blur.default_blur_sigma()

  # The `:sigma` a strong float blur is brought down to, in pixels of the
  # reduced image, and the coarsest mask that is done for. With these the
  # result is within about one level in 255 of a blur at full size.
  @reduced_blur_sigma 4
  @reduced_blur_min_amplitude 0.05

  # The radius from which `unsharp_mask/2` averages on a reduced image, where
  # the radius is then 16 to 32 pixels.
  @reduced_average_radius 48

  # if the ratio between width and height differs
  # by less than this amount, consider the image
  # to be square
  @square_when_ratio_less_than 0.0

  # The percent from absolute black and
  # absolute white in equalize/2 for
  # :each band option.
  @level_trim_percent 0.3

  # The default window applied to Operation.rank/3
  # when used in Image.reduce_noise/2
  @default_median_window_size 3

  # The percent from range of the tone
  # curve when equalizing luminance.
  @min_luminance 1.0
  @max_luminance 99.0

  # How many bins to use to calculate an approximate
  # dominant color. The maximum is 256. Larger numbers
  # significantly slow calculation.
  @dominant_bins 16

  # The default number of clusters for `k_means/2` and colors for
  # `reduce_colors/2`, and the chromatic weight both use, which is
  # `Color.Palette.KMeans.fit/3`'s default.
  @default_clusters 16
  @default_ab_weight 2.0
  @k_means_fit_options [:seed, :ab_weight, :max_iterations, :tolerance]

  # How many of the most common colors
  # to return in dominant_color/2
  @dominant_top_n 1

  # Default method used by dominant_color/2
  @dominant_method :histogram

  # Default libimagequant effort (1-10) used when method: :imagequant
  @dominant_effort 7

  # Default libimagequant dithering amount used when method: :imagequant.
  # Zero preserves palette colors exactly (no error-diffused output),
  # which is what we want when extracting a palette.
  @dominant_dither 0.0

  # For erode/2 and dilate/2 this is acceptable
  # range for the radius parameter.
  @rank_radius_range 1..100

  # 'heic': the usual HEIF images
  # 'heix': 10bit images, or anything that uses h265 with range extension
  # 'hevc', 'hevx': brands for image sequences
  # 'heim': multiview
  # 'heis': scalable
  # 'hevm': multiview sequence
  # 'hevs': scalable sequence
  @heic_types ["heic", "heix", "hevc", "hevx", "heim", "heis", "hevm", "hevs", "mif1", "avif"]

  @headline_distance_from_top 0.03
  @text_distance_from_bottom 0.03

  @rotation_encoding %{
    VIPS_ANGLE_D0: 0,
    VIPS_ANGLE_D90: 90,
    VIPS_ANGLE_D180: 180,
    VIPS_ANGLE_D270: 270
  }

  @metadata_fields %{
    exif: "exif-data",
    xmp: "xmp-data",
    iptc: "iptc-data"
  }

  @metadata_names Map.keys(@metadata_fields)

  # The header fields that describe the picture rather than how to show
  # it: what `has_metadata?/1` looks for. libvips holds each EXIF tag as
  # an "exif-ifd…" field and each PNG text chunk as a
  # "png-comment-<index>-<keyword>" field.
  @describing_fields ["exif-data", "jpeg-thumbnail-data", "xmp-data", "iptc-data", "gif-comment"]
  @describing_prefixes ["exif-ifd", "png-comment-"]

  # The frames of an animation and how long each is shown.
  @animation_fields ["page-height", "n-pages", "delay", "loop"]

  @y_band 1
  @x_band 0

  # Max value for an sRGB image
  @max_rgb_band_value 256

  @delta_e_versions [:de76, :de00, :decmc]
  @default_delta_e_version :de00

  # The standard Microsoft / Adobe sepia matrix. Applied via
  # libvips `recomb`, which multiplies each pixel by a 3x3
  # matrix. `Image.sepia/2` blends this matrix with the
  # identity according to the requested strength.
  @sepia_matrix [
    [0.393, 0.769, 0.189],
    [0.349, 0.686, 0.168],
    [0.272, 0.534, 0.131]
  ]

  # ITU-R BT.601 luma weights — the standard "perceived
  # lightness" projection from sRGB to greyscale.
  @luma_r 0.299
  @luma_g 0.587
  @luma_b 0.114

  @valid_fade_edges [:top, :bottom, :left, :right]

  # The iTerm2 Image Preview protocol is:
  # ESC ] 1337 ; File = [arguments] : base-64 encoded file contents ^G

  # Decimal 27
  @esc <<0x1B>>
  # Decimal 7
  @ctrl_g <<0x07>>

  # libvips' TIFF, HEIF, JPEG XL and JPEG 2000 savers fail when writing
  # to a stream (TIFF and HEIF seek back to finish their headers), so
  # these are written to memory and streamed as one chunk.
  @seeking_suffixes [".tif", ".tiff", ".heic", ".heif", ".jxl", ".jp2"]

  # The settings of `cartoonify/2`, fitted to Cloudinary's e_cartoonify on
  # a 400 pixel wide photo, so that the same line strength and color
  # reduction give a similar picture. A pair moves from its first value to
  # its second as the line strength (`:dark_level`, `:bw_dark_level`,
  # `:lift`, `:edge_contrast`, `:rounding`, `:softness`) or the color
  # reduction (`:saturation`, `:levels`, `:gain`) goes from 0 to 100. Grey
  # levels are those of the smoothed image.
  @cartoon %{
    median_size: 3,
    saturation: {1.0, 1.4},
    levels: {48, 10},
    gain: {1.0, 1.6},
    lift: {0.0, -10.0},
    dark_level: {100.0, 98.0},
    bw_dark_level: {-10.0, 72.0},
    bw_levels: 6,
    bw_gain: 2.0,
    bw_white: 150.0,
    edge_sigma: 8.0,
    edge_contrast: {16.0, 3.0},
    rounding: {-1.0, 2.0},
    softness: {0.8, 0.0}
  }

  # A blur narrower than this is skipped in `cartoonify/2`.
  @minimum_cartoon_sigma 0.3

  @default_max_width "1000"
  @max_width_env_key "IMAGE_PREVIEW_MAX_WIDTH"

  # The range of each band in the color spaces whose bands do not share
  # one range, used to scale `Image.compare/3`'s difference mask. See
  # `band_maxima/1`.
  @color_space_band_maxima %{
    lab: [100.0, 128.0, 128.0],
    labq: [100.0, 128.0, 128.0],
    lch: [100.0, 128.0, 360.0],
    oklab: [1.0, 0.4, 0.4],
    oklch: [1.0, 0.4, 360.0],
    xyz: [95.047, 100.0, 108.883],
    yxy: [100.0, 1.0, 1.0],
    cmc: [100.0, 50.0, 360.0]
  }

  @doc """
  Guards whether the given struct is an image type
  either `Vix.Vips.Image` or `Vix.Vips.MutableImage`.

  ### Arguments

  * `image_type` is the struct module, as in `%image_type{} = image`.

  ### Returns

  * `true` or `false`.

  """
  defguard is_image(image_type) when image_type in [Vimage, MutableImage]

  @doc """
  Guards whether the coordinates can be reasonably
  interpreted as a bounding box.

  `left` and `top` when positive are relative to
  the left and top of the image respectively. When
  negative they are relative to the right and bottom
  of the image.

  ### Arguments

  * `left` is the integer left edge of the box.

  * `top` is the integer top edge of the box.

  * `width` is the width of the box as a positive integer.

  * `height` is the height of the box as a positive integer.

  ### Returns

  * `true` or `false`.

  """
  @doc subject: "Guard"
  defguard is_box(left, top, width, height)
           when is_integer(left) and is_integer(top) and is_integer(width) and is_integer(height) and
                  width > 0 and height > 0

  @doc """
  Guards whether four corners are a rectangular bounding box.
  The corners are `{x, y}` 2-tuples that must represent a
  rectangle (not an arbitrary quadrilateral).

  ### Arguments

  * `top_left` is the `{x, y}` top left corner.

  * `top_right` is the `{x, y}` top right corner.

  * `bottom_right` is the `{x, y}` bottom right corner.

  * `bottom_left` is the `{x, y}` bottom left corner.

  ### Returns

  * `true` or `false`.

  """
  @doc subject: "Guard"
  defguard is_rectangle(top_left, top_right, bottom_right, bottom_left)
           when is_tuple(top_left) and
                  is_tuple(top_right) and
                  is_tuple(bottom_right) and
                  is_tuple(bottom_left) and
                  elem(top_left, 0) == elem(bottom_left, 0) and
                  elem(top_right, 0) == elem(bottom_right, 0) and
                  elem(top_left, 1) == elem(top_right, 1) and
                  elem(bottom_right, 1) == elem(bottom_left, 1)

  @doc """
  Guards whether a number can be reasonably interpreted
  as a size (as in size of a crop or mask).

  ### Arguments

  * `size` is any term. It is a size when it is a positive integer.

  ### Returns

  * `true` or `false`.

  """
  @doc subject: "Guard"
  defguard is_size(size) when is_integer(size) and size > 0

  @doc """
  Guards whether a term might be reasonably interpreted
  as an image pixel — that is, *not* a `Vix.Vips.Image` or
  `Vix.Vips.MutableImage`, but anything else `Color.new/2`
  (or `Image.Pixel.to_pixel/3`) could turn into a pixel.

  Accepts numbers, lists, atoms (CSS named colours),
  binary inputs (hex strings, named colours), and `Color.*`
  structs. `Vix.Vips.Image` / `Vix.Vips.MutableImage` are
  explicitly excluded so callers can dispatch between
  "image" and "color" arguments cleanly.

  ### Arguments

  * `value` is any term.

  ### Returns

  * `true` or `false`.

  """
  @doc subject: "Guard"
  defguard is_pixel(value)
           when is_number(value) or
                  (is_list(value) and value != [] and length(value) <= 5) or
                  is_binary(value) or
                  (is_atom(value) and value not in [nil, true, false]) or
                  (is_struct(value) and
                     not is_struct(value, Vix.Vips.Image) and
                     not is_struct(value, Vix.Vips.MutableImage))

  @doc """
  Guards whether a value is a percentage as represented
  by a float between `-1.0` and `1.0`.

  ### Arguments

  * `value` is any term.

  ### Returns

  * `true` or `false`.

  """
  @doc subject: "Guard"
  defguard is_percent(value) when is_float(value) and value >= -1.0 and value <= 1.0

  @doc """
  Guards whether a value is a positive percentage as represented
  by a float from `0.0` to `1.0` inclusive.

  The float requirement is significant: floats are interpreted
  as percentages and integers as pixel dimensions wherever both
  are accepted.

  ### Arguments

  * `value` is any term.

  ### Returns

  * `true` or `false`.

  """
  @doc subject: "Guard"
  defguard is_positive_percent(value) when is_float(value) and value >= 0.0 and value <= 1.0

  @doc """
  Guards whether a value is a multiplier as represented
  by a number greater than or equal to `0`.

  ### Arguments

  * `value` is any term.

  ### Returns

  * `true` or `false`.

  """
  @doc subject: "Guard"
  defguard is_multiplier(value) when is_number(value) and value >= 0

  @doc """
  Create a new image of the given dimensions.

  ### Arguments

  Either `width` and `height` OR `image` should be
  provided.

  * `width` is the image width as an integer.

  * `height` is the image height as an integer.

  * `image` is an image from which the `width`, `height` are
    derived.

  * `options` is a keyword list of options.

  ### Options

  * `:color` defines the color of the image. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The default is `0`, meaning black. The color
    can also be supplied as a CSS color name as a
    string or atom. For example: `:misty_rose`. See
    `Color.new/2` from the Color library.

  * `:bands` defines the number of bands (channels)
    to be created. The default is the number of bands of
    `:color` option or if `:color` is an integer then the
    default value is `3`. A named color is fitted to an
    explicit `:bands`: one band more than the color gives adds
    an opaque alpha band, one fewer drops the color's alpha, and
    any other difference returns a `:wrong_band_count` error.

  * `:format` defines the format of the image. The
    default is `{:u, 8}`, except when a named color is
    converted into another color space (see `:colorspace`),
    where the default is the format libvips uses for that
    color space: `{:f, 32}` for `:lab`, `:lch`, `:oklab`,
    `:oklch`, `:xyz`, `:yxy`, `:cmc` and `:scrgb`, `{:s, 16}`
    for `:labs`, `{:u, 16}` for `:rgb16` and `:grey16`, and
    `{:u, 8}` for the others. A `:format` given explicitly is
    always used.

  * `:colorspace` defines the color space of the image.
    The default is the one libvips gives an image of that band
    count and format: `:bw` for one or two bands (`:grey16` for
    `{:u, 16}`), `:srgb` for three or four (`:rgb16` for
    `{:u, 16}`) and `:multiband` for more. The last band of a
    two-band greyscale or four-band sRGB image is alpha. A named
    color (an atom, a string
    or a `Color` struct) is converted into this color space,
    so `Image.new(1, 1, color: :red, colorspace: :lab)` holds
    the Lab value of red. A list of numbers is taken to be
    already encoded for the color space and is used as given.
    A `:labq` image cannot hold an alpha band.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Notes

  * Either `width` and `height` OR `image` should
    be provided as arguments but NOT both.

  ### Examples

        # 100x100 pixel image of dark blue slate color
        iex> {:ok, _image} = Image.new(100, 100, color: :dark_slate_blue)

        # 100x100 pixel green image, fully transparent
        iex> {:ok, _image} = Image.new(100, 100, color: [0, 255, 0, 255], bands: 4)

  """
  @doc subject: "Load and save"

  @spec new(width :: pos_integer(), height :: pos_integer()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def new(width, height)
      when is_integer(width) and is_integer(height) and width > 0 and height > 0 do
    new(width, height, [])
  end

  @spec new(image :: Vimage.t(), options :: Options.New.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def new(%Vimage{} = image, options) do
    {width, height, bands} = Image.shape(image)
    options = Keyword.put_new(options, :bands, bands)

    new(width, height, options)
  end

  @doc subject: "Load and save"

  @spec new(width :: pos_integer(), height :: pos_integer(), options :: Options.New.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def new(width, height, options)
      when is_integer(width) and is_integer(height) and width > 0 and height > 0 do
    with {:ok, options} <- Options.New.validate_options(options),
         {:ok, pixel} <- new_pixel(options),
         {:ok, image} <- Operation.embed(pixel, 0, 0, width, height, extend: :VIPS_EXTEND_COPY) do
      Operation.copy(image,
        interpretation: options.colorspace,
        xres: options.x_res,
        yres: options.y_res,
        xoffset: options.x_offset,
        yoffset: options.y_offset
      )
    end
  end

  # A named color arrives as sRGB values, three bands or four with alpha.
  # When another color space is requested, libvips converts the pixel into
  # it, which also sets the band count and format that color space uses.
  # The result is then fitted to an explicit `:bands`.
  defp new_pixel(%{named_color: true} = options) do
    with {:ok, black} <- Operation.black(1, 1, bands: length(options.color)),
         {:ok, srgb} <- Image.Math.add(black, options.color),
         {:ok, srgb} <- Operation.cast(srgb, :VIPS_FORMAT_UCHAR),
         {:ok, srgb} <- Operation.copy(srgb, interpretation: :VIPS_INTERPRETATION_sRGB),
         {:ok, converted} <- convert_new_pixel(srgb, options.convert_to),
         {:ok, fitted} <- fit_new_pixel(converted, options) do
      cast_new_pixel(fitted, options.format)
    end
  end

  # A numeric color is already encoded, one value per band.
  defp new_pixel(options) do
    with {:ok, black} <- Operation.black(1, 1, bands: options.bands),
         {:ok, colored} <- Image.Math.add(black, options.color) do
      cast_new_pixel(colored, options.format)
    end
  end

  defp convert_new_pixel(pixel, nil) do
    {:ok, pixel}
  end

  defp convert_new_pixel(pixel, colorspace) do
    Operation.colourspace(pixel, colorspace)
  end

  # An explicit band count one more than the color gives adds an opaque
  # alpha band, and one fewer drops the color's alpha. Any other difference
  # cannot be reconciled.
  defp fit_new_pixel(pixel, %{explicit_bands: false}) do
    {:ok, pixel}
  end

  defp fit_new_pixel(pixel, %{bands: bands} = options) do
    pixel_bands = bands(pixel)
    alpha? = has_alpha?(pixel)

    cond do
      bands == pixel_bands ->
        {:ok, pixel}

      bands == pixel_bands + 1 and not alpha? ->
        add_alpha(pixel, :opaque)

      bands == pixel_bands - 1 and alpha? ->
        Operation.extract_band(pixel, 0, n: bands)

      true ->
        {:error, new_band_count_error(pixel_bands, options)}
    end
  end

  defp new_band_count_error(pixel_bands, options) do
    %Image.Error{
      reason: :wrong_band_count,
      operation: :new,
      value: options.bands,
      message:
        "The color gives #{pixel_bands} bands in #{inspect(Image.Interpretation.decode_interpretation(options.colorspace))} " <>
          "but :bands is #{options.bands}"
    }
  end

  # A `nil` format keeps the format of a converted named color.
  defp cast_new_pixel(pixel, nil) do
    {:ok, pixel}
  end

  defp cast_new_pixel(pixel, format) do
    Operation.cast(pixel, format)
  end

  @doc """
  Return a new image of the given dimensions and
  background color or raise an exception.

  ### Arguments

  Either `width` and `height` OR `image` should be
  provided.

  * `width` is the image width as an integer.

  * `height` is the image height as an integer.

  * `image` is an image from which the `width`, `height` re
    derived.

  * `options` is a keyword list of options.

  ### Options

  * `:bands` defines the number of bands (channels)
    to be created. The default is the number of bands of
    `:color` option or if `:color` is an integer then the
    default value is `3`. A named color is fitted to an
    explicit `:bands`: one band more than the color gives adds
    an opaque alpha band, one fewer drops the color's alpha, and
    any other difference returns a `:wrong_band_count` error.

  * `:color` defines the color of the image. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The default is `0`, meaning black. The color
    can also be supplied as a CSS color name as a
    string or atom. For example: `:misty_rose`. See
    `Color.new/2` from the Color library.

  * `:format` defines the format of the image. The
    default is `{:u, 8}`, except when a named color is
    converted into another color space (see `:colorspace`),
    where the default is the format libvips uses for that
    color space: `{:f, 32}` for `:lab`, `:lch`, `:oklab`,
    `:oklch`, `:xyz`, `:yxy`, `:cmc` and `:scrgb`, `{:s, 16}`
    for `:labs`, `{:u, 16}` for `:rgb16` and `:grey16`, and
    `{:u, 8}` for the others. A `:format` given explicitly is
    always used.

  * `:colorspace` defines the color space of the image.
    The default is the one libvips gives an image of that band
    count and format: `:bw` for one or two bands (`:grey16` for
    `{:u, 16}`), `:srgb` for three or four (`:rgb16` for
    `{:u, 16}`) and `:multiband` for more. The last band of a
    two-band greyscale or four-band sRGB image is alpha. A named
    color (an atom, a string
    or a `Color` struct) is converted into this color space,
    so `Image.new(1, 1, color: :red, colorspace: :lab)` holds
    the Lab value of red. A list of numbers is taken to be
    already encoded for the color space and is used as given.
    A `:labq` image cannot hold an alpha band.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Notes

  * Either `width` and `height` OR `image` should
    be provided as arguments but NOT both.

  ### Examples

        # 100x100 pixel image of dark blue slate color
        iex> image = Image.new!(100, 100, color: :dark_slate_blue)
        iex> Image.shape(image)
        {100, 100, 3}

        # 100x100 pixel green image, fully transparent
        iex> image = Image.new!(100, 100, color: [0, 255, 0, 1], bands: 4)
        iex> Image.shape(image)
        {100, 100, 4}

  """
  @doc subject: "Load and save"
  @spec new!(width :: pos_integer(), height :: pos_integer()) ::
          Vimage.t() | no_return()

  def new!(width, height)
      when is_integer(width) and is_integer(height) and width > 0 and height > 0 do
    case new(width, height) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @spec new!(image :: Vimage.t(), options :: Options.New.t()) ::
          Vimage.t() | no_return()

  def new!(%Vimage{} = image, options) do
    case new(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc subject: "Load and save"

  @spec new!(width :: pos_integer(), height :: pos_integer(), options :: Options.New.t()) ::
          Vimage.t() | no_return()

  def new!(width, height, options)
      when is_integer(width) and is_integer(height) and width > 0 and height > 0 do
    case new(width, height, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Create a new image of the same shape as the
  provided image.

  The function creates a new image with the same
  width, height and bands as the image argument and
  a color of `:black`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` from
    which the new images `width` and `height` and
    `bands` will be derived.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> base = Image.new!(5, 10, color: :red)
      iex> {:ok, image} = Image.new(base)
      iex> Image.shape(image)
      {5, 10, 3}
      iex> Image.get_pixel(image, 0, 0)
      {:ok, [0, 0, 0]}

  """
  @doc subject: "Load and save", since: "0.1.13"

  @spec new(image :: Vimage.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def new(%Vimage{} = image) do
    new(image, [])
  end

  @doc """
  Return a new image of the same shape as the
  provided image or raise an exception.

  The function creates a new image with the same
  width, height and bands as the image argument.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` from
    which the new images `width` and `height` and
    `bands` will be derived.

  * `options` is a keyword list of options.

  ### Options

  * `:bands` defines the number of bands (channels)
    to be created. The default is the number of bands
    in `image`. A named color is fitted to it: one band more
    than the color gives adds an opaque alpha band, one fewer
    drops the color's alpha, and any other difference returns a
    `:wrong_band_count` error.

  * `:color` defines the color of the image. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The default is `0`, meaning black. The color
    can also be supplied as a CSS color name as a
    string or atom. For example: `:misty_rose`. See
    `Color.new/2` from the Color library.

  * `:format` defines the format of the image. The
    default is `{:u, 8}`, except when a named color is
    converted into another color space (see `:colorspace`),
    where the default is the format libvips uses for that
    color space: `{:f, 32}` for `:lab`, `:lch`, `:oklab`,
    `:oklch`, `:xyz`, `:yxy`, `:cmc` and `:scrgb`, `{:s, 16}`
    for `:labs`, `{:u, 16}` for `:rgb16` and `:grey16`, and
    `{:u, 8}` for the others. A `:format` given explicitly is
    always used.

  * `:colorspace` defines the color space of the image.
    The default is the one libvips gives an image of that band
    count and format: `:bw` for one or two bands (`:grey16` for
    `{:u, 16}`), `:srgb` for three or four (`:rgb16` for
    `{:u, 16}`) and `:multiband` for more. The last band of a
    two-band greyscale or four-band sRGB image is alpha. A named
    color (an atom, a string
    or a `Color` struct) is converted into this color space,
    so `Image.new(1, 1, color: :red, colorspace: :lab)` holds
    the Lab value of red. A list of numbers is taken to be
    already encoded for the color space and is used as given.
    A `:labq` image cannot hold an alpha band.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> base = Image.new!(5, 10, color: :red)
      iex> image = Image.new!(base)
      iex> Image.shape(image)
      {5, 10, 3}

  """
  @doc subject: "Load and save", since: "0.1.13"

  @spec new!(image :: Vimage.t()) :: Vimage.t() | no_return()

  def new!(%Vimage{} = image) do
    case new(image, []) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Opens an image file or stream for image processing.

  ### Arguments

  * `image_path_or_stream_or_binary` is the file system path to an image
    file or a `t:File.Stream.t/0` or any `t:Enumerable.t/0`. It
    can also be the binary of a JPEG, PNG, WebP, GIF, TIFF, HEIF
    (including HEIC and AVIF), JPEG XL, JPEG 2000 or SVG image,
    recognised by its first bytes. Whether it can be decoded
    depends on the libvips in use; see `Image.decodes?/1`.

  * `options` is a keyword list of options. The default is
    `[access: :random]` for all images except images
    derived from binary image data.

  ### Options

  The available options depend upon the image type.

  #### All image types

  * `:access` is the file access mode, either `:random`
    or `:sequential`. The default is `:random`.
    When `:sequential`, `Image` (via `Vix`) is able
    to support streaming transformations and optimise
    memory usage more effectively. However `:sequential`
    also means that some operations cannot be completed
    because they would require non-sequential access to
    the image. In these cases, `:random` access is required.

  * `:fail_on` sets the error level at which image
    loading and decoding will stop. The default is `:none`.
    Each error state implies all the states before it such
    that `:error` implies also `:truncated`.

  * `:gain_map` sets what happens to the gain map of an UltraHDR
    image. `:keep` (the default) keeps it so that `Image` carries it
    through later operations and `Image.write/3` saves an UltraHDR JPEG.
    `:drop` removes it, so the image is plain SDR. `:apply` renders the
    image to HDR with `Image.GainMap.apply/1`, returning an scRGB image.
    An image without a gain map is unaffected by `:keep` and `:drop`.

  #### JPEG image options

  * `:shrink` is an integer factor in the range `1..16` by
    which the image is reduced upon loading. This is an
    optimization that can result in improved performance and
    reduced memory usage if the image is being loaded
    with the intent to resize it to smaller dimensions. The
    default value is `1` meaning no shrink-on-load.

    `:shrink` may also be a function of one argument. It is
    called with the image as opened from its header, before
    any pixel is decoded, so it can read the original size,
    and returns the factor by which the caller will reduce
    the image. The image is then opened again as libvips
    `thumbnail` would open it: a JPEG (UltraHDR too, with
    its gain map) is shrunk by 2, 4 or 8, leaving at least
    a factor of 2 for the caller's own resize, and a WebP is
    decoded at the reduced size. Other formats are opened
    whole. A stream is read into memory first. This
    function form applies to every format.

  #### WEBP options

  * `:scale` will scale the image on load. The value is
    a number greater than `0` and less than or equal
    to `1024` with a default of `1` meaning no scaling
    on load. Numbers less than `1.0` scale the image down
    so that a scale of `0.5` will halve the image size on
    load.

  * `:page` indicates the first page to be loaded. The
    value is in the range `0..100_000` with a default
    value of `0`. This parameter is useful on animated images.

  * `:pages` indicates the number of pages to load.
    The value must be between `-1` and `100_000`. The default
    value is `1`.  A value of `-1` would load all the available
    pages which is useful if you want to keep the animation of
    the input image. The atom `:all` can be used in place of
    `-1` to indicate all pages should be loaded.

  #### TIFF options

  * `:page` indicates the first page to be loaded. The
    value is in the range `0..100_000` with a default
    value of `0`. This parameter is useful on animated images.

  * `:pages` indicates the number of pages to load.
    The value must be between `-1` and `100_000`. The default
    value is `1`.  A value of `-1` would load all the available
    pages which is useful if you want to keep the animation of
    the input image. The atom `:all` can be used in place of
    `-1` to indicate all pages should be loaded.

  #### GIF options

  * `:page` indicates the first page to be loaded. The
    value is in the range `0..100_000` with a default
    value of `0`. This parameter is useful on animated images.

  * `:pages` indicates the number of pages to load.
    The value must be between `-1` and `100_000`. The default
    value is `1`.  A value of `-1` would load all the available
    pages which is useful if you want to keep the animation of
    the input image. The atom `:all` can be used in place of
    `-1` to indicate all pages should be loaded.

  #### PNG options

  * There are no PNG-specific image loading
    options.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, message}`.

  ### Example

      iex> {:ok, image} = Image.open("./test/support/images/Kip_small.jpg")
      iex> Image.shape(image)
      {300, 328, 3}

  """
  @doc subject: "Load and save"

  @spec open(path_or_stream_or_binary :: image_data(), options :: Open.image_open_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def open(path_or_stream_or_binary, options \\ [])

  # A `:gain_map` option is handled here, once, after the image has loaded,
  # rather than passed to libvips as a loader option.
  def open(path_or_stream_or_binary, options) when is_list(options) do
    {gain_map, options} = Keyword.pop(options, :gain_map, :keep)

    with {:ok, gain_map} <- validate_gain_map_option(gain_map),
         {:ok, image} <- open_shrunk(path_or_stream_or_binary, options, &open_source/2) do
      open_gain_map(image, gain_map)
    end
  end

  def open(path_or_stream_or_binary, options) do
    open_source(path_or_stream_or_binary, options)
  end

  # A `:shrink` function chooses the shrink from the image's header. The
  # image is opened once to read the header, which decodes no pixels, and
  # again with the loader option its format takes. A stream is read into
  # memory first, so that it can be opened twice.
  defp open_shrunk(source, options, open_fun) do
    shrink = Keyword.get(options, :shrink)

    if is_function(shrink, 1) do
      options = Keyword.delete(options, :shrink)

      with {:ok, source} <- replayable(source),
           {:ok, header} <- open_fun.(source, options),
           {:ok, loader_options} <- shrink_on_load(header, shrink.(header)) do
        reopen(source, header, options, loader_options, open_fun)
      end
    else
      open_fun.(source, options)
    end
  end

  defp replayable(source) when is_binary(source) do
    {:ok, source}
  end

  defp replayable(%File.Stream{line_or_bytes: bytes} = source) when not is_integer(bytes) do
    {:ok, source}
  end

  defp replayable(source) do
    if stream?(source) do
      stream_to_binary(source)
    else
      {:ok, source}
    end
  end

  defp reopen(_source, header, _options, [], _open_fun) do
    {:ok, header}
  end

  defp reopen(source, _header, options, loader_options, open_fun) do
    open_fun.(source, Keyword.merge(options, loader_options))
  end

  # The loader options for an image that will be reduced by `factor`, as
  # libvips `thumbnail` chooses them. A JPEG (UltraHDR too, whose gain map
  # shrinks with it) is shrunk by 2, 4 or 8, leaving at least a factor of
  # two for the final reduce, since a shrink on load is a block average. A
  # WebP is decoded at the reduced size itself. Other formats are opened
  # whole.
  defp shrink_on_load(header, factor) when is_number(factor) and factor > 0 do
    case VipsImage.header_value(header, "vips-loader") do
      {:ok, "jpegload" <> _rest} -> {:ok, jpeg_shrink(factor)}
      {:ok, "uhdrload" <> _rest} -> {:ok, jpeg_shrink(factor)}
      {:ok, "webpload" <> _rest} when factor > 1 -> {:ok, [scale: 1 / factor]}
      _other -> {:ok, []}
    end
  end

  defp shrink_on_load(_header, factor) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :open,
       value: {:shrink, factor},
       message: "A :shrink function must return a positive number. It returned #{inspect(factor)}"
     }}
  end

  defp jpeg_shrink(factor) when factor >= 16 do
    [shrink: 8]
  end

  defp jpeg_shrink(factor) when factor >= 8 do
    [shrink: 4]
  end

  defp jpeg_shrink(factor) when factor >= 4 do
    [shrink: 2]
  end

  defp jpeg_shrink(_factor) do
    []
  end

  defp validate_gain_map_option(gain_map) when gain_map in [:keep, :drop, :apply] do
    {:ok, gain_map}
  end

  defp validate_gain_map_option(gain_map) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :open,
       value: {:gain_map, gain_map},
       message: "Invalid :gain_map option #{inspect(gain_map)}; expected :keep, :drop or :apply"
     }}
  end

  defp open_gain_map(image, :keep) do
    {:ok, image}
  end

  defp open_gain_map(image, :drop) do
    GainMap.remove(image)
  end

  defp open_gain_map(image, :apply) do
    GainMap.apply(image)
  end

  # JPEG signature
  defp open_source(<<0xFF, 0xD8, 0xFF, _::binary>> = image, options) do
    open_binary(image, options)
  end

  # PNG signature
  png =
    quote do
      <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, _::size(32), "IHDR", _::binary>>
    end

  defp open_source(unquote(png) = image, options) do
    open_binary(image, options)
  end

  # WEBP signature
  defp open_source(<<"RIFF", _::size(32), "WEBP", _::binary>> = image, options) do
    open_binary(image, options)
  end

  # GIF87a signature
  defp open_source(<<0x47, 0x49, 0x46, 0x38, 0x37, 0x61, _::binary>> = image, options) do
    open_binary(image, options)
  end

  # GIF89a signature
  defp open_source(<<0x47, 0x49, 0x46, 0x38, 0x39, 0x61, _::binary>> = image, options) do
    open_binary(image, options)
  end

  # TIF little endian
  defp open_source(<<0x49, 0x49, 0x2A, 0x00, _::binary>> = image, options) do
    open_binary(image, options)
  end

  # TIF big endian
  defp open_source(<<0x4D, 0x4D, 0x00, 0x2A, _::binary>> = image, options) do
    open_binary(image, options)
  end

  defp open_source(<<_::bytes-4, "ftyp", type::bytes-4, _rest::binary>> = image, options)
       when type in @heic_types do
    open_binary(image, options)
  end

  # JPEG XL codestream
  defp open_source(<<0xFF, 0x0A, _::binary>> = image, options) do
    open_binary(image, options)
  end

  # JPEG XL container
  defp open_source(<<0, 0, 0, 0x0C, "JXL ", 0x0D, 0x0A, 0x87, 0x0A, _::binary>> = image, options) do
    open_binary(image, options)
  end

  # JPEG 2000 codestream
  defp open_source(<<0xFF, 0x4F, 0xFF, 0x51, _::binary>> = image, options) do
    open_binary(image, options)
  end

  # JPEG 2000 container (JP2)
  defp open_source(<<0, 0, 0, 0x0C, "jP  ", 0x0D, 0x0A, 0x87, 0x0A, _::binary>> = image, options) do
    open_binary(image, options)
  end

  # SVG starting with either svg or xml tag
  defp open_source(<<"<svg ", _::binary>> = image, options) do
    open_binary(image, options)
  end

  defp open_source(<<"<?xml ", _::binary>> = image, options) do
    open_binary(image, options)
  end

  # A file path
  defp open_source(image_path, options) when is_binary(image_path) do
    with {:ok, options} <- Options.Open.validate_options(options) do
      image_path
      |> String.split("[", parts: 2)
      |> do_open(options)
    end
  end

  # A File stream
  defp open_source(%File.Stream{line_or_bytes: bytes} = image_stream, options)
       when is_integer(bytes) do
    open_enum(image_stream, options)
  end

  defp open_source(%File.Stream{}, _options) do
    message =
      "File stream must specify the number of bytes to read. " <>
        "It should be opened as File.stream!(path, options, bytes) where bytes " <>
        "is the number of bytes to read on each iteration."

    {:error, %Image.Error{reason: :invalid_stream, operation: :open, message: message}}
  end

  # Any other stream
  defp open_source(image_stream, options) do
    if stream?(image_stream) do
      open_enum(image_stream, options)
    else
      {:error,
       %Image.Error{
         reason: :invalid_argument,
         operation: :open,
         value: image_stream,
         message:
           "Invalid image source #{inspect(image_stream, limit: 4)}. " <>
             "Must be a path, an image binary or a stream"
       }}
    end
  end

  defp stream?(%_struct{} = value) do
    not is_nil(Enumerable.impl_for(value))
  end

  defp stream?(value) do
    is_list(value) or is_function(value)
  end

  defp do_open([path], options) do
    if File.exists?(path) do
      open_path(path, options)
    else
      {:error, Image.Error.wrap(:enoent, operation: :open, path: path)}
    end
  end

  defp do_open([path, _open_options], options) do
    if File.exists?(path) do
      open_path(path, options)
    else
      {:error, Image.Error.wrap(:enoent, operation: :open, path: path)}
    end
  end

  defp open_path(path, options) do
    case VipsImage.new_from_file(path, options) do
      {:ok, image} -> {:ok, image}
      {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :open, path: path)}
    end
  end

  # Rename the `:operation` from `:from_binary` to `:open` when reaching
  # it through `open` instead of directly through `from_binary`
  defp open_binary(image, options) do
    case from_binary(image, options) do
      {:ok, image} -> {:ok, image}
      {:error, error} -> {:error, Image.Error.wrap(error, operation: :open)}
    end
  end

  # libvips reads a stream into memory before it opens it, as
  # `Vix.Vips.Image.new_from_enum/2` does, so the stream is read here and
  # opened as a binary. Its loader then takes the options a binary takes:
  # a format without pages ignores `:pages` and `:page`, which a loader
  # string given to `new_from_enum/2` would refuse.
  defp open_enum(image_stream, options) do
    case stream_to_binary(image_stream) do
      {:ok, binary} -> open_binary(binary, options)
      {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :open)}
    end
  end

  # The chunks of a stream are the caller's, so one that is not iodata is
  # an error to return. `IO.iodata_to_binary/1` has no form that returns
  # one.
  defp stream_to_binary(image_stream) do
    {:ok, image_stream |> Enum.to_list() |> IO.iodata_to_binary()}
  rescue
    ArgumentError -> {:error, "The stream must be a stream of binaries or iodata"}
  end

  defp loader_options(options) do
    "[" <> Enum.map_join(options, ",", &loader_option/1) <> "]"
  end

  # Numeric arrays (e.g. `background=0 128 0`) are space separated in a
  # filename suffix string.
  defp loader_option({key, [number | _rest] = value}) when is_number(number) do
    "#{key}=" <> Enum.map_join(value, " ", &to_string/1)
  end

  # Flag-valued options are passed to libvips as a list of flag atoms.
  # In a filename suffix string flags are written by name joined with `:`,
  # e.g. `keep=VIPS_FOREIGN_KEEP_EXIF:VIPS_FOREIGN_KEEP_XMP`.
  defp loader_option({key, value}) when is_list(value) do
    "#{key}=" <> Enum.map_join(value, ":", &to_string/1)
  end

  defp loader_option({key, value}) do
    "#{key}=#{value}"
  end

  @doc """
  Opens an image file for image processing
  returning an image or raising an exception.

  ### Arguments

  * `image_path_or_stream_or_binary` is the file system path to an image
    file or a `t:File.Stream.t/0` or any `t:Enumerable.t/0`. It
    can also be the binary of a JPEG, PNG, WebP, GIF, TIFF, HEIF
    (including HEIC and AVIF), JPEG XL, JPEG 2000 or SVG image,
    recognised by its first bytes. Whether it can be decoded
    depends on the libvips in use; see `Image.decodes?/1`.

  * `options` is a keyword list of options. The default is
    `[access: :random]` for all images except images
    derived from binary image data.

  ### Options

  The available options depend upon the image type.

  #### All image types

  * `:access` is the file access mode, either `:random`
    or `:sequential`. The default is `:random`.
    When `:sequential`, `Image` (via `Vix`) is able
    to support streaming transformations and optimise
    memory usage more effectively. However `:sequential`
    also means that some operations cannot be completed
    because they would require non-sequential access to
    the image. In these cases, `:random` access is required.

  * `:fail_on` sets the error level at which image
    loading and decoding will stop. The default is `:none`.
    Each error state implies all the states before it such
    that `:error` implies also `:truncated`.

  * `:gain_map` sets what happens to the gain map of an UltraHDR
    image. `:keep` (the default) keeps it so that `Image` carries it
    through later operations and `Image.write/3` saves an UltraHDR JPEG.
    `:drop` removes it, so the image is plain SDR. `:apply` renders the
    image to HDR with `Image.GainMap.apply/1`, returning an scRGB image.
    An image without a gain map is unaffected by `:keep` and `:drop`.

  #### JPEG image options

  * `:shrink` is an integer factor in the range `1..16` by
    which the image is reduced upon loading. This is an
    optimization that can result in improved performance and
    reduced memory usage if the image is being loaded
    with the intent to resize it to smaller dimensions. The
    default value is `1` meaning no shrink-on-load.

    `:shrink` may also be a function of one argument. It is
    called with the image as opened from its header, before
    any pixel is decoded, so it can read the original size,
    and returns the factor by which the caller will reduce
    the image. The image is then opened again as libvips
    `thumbnail` would open it: a JPEG (UltraHDR too, with
    its gain map) is shrunk by 2, 4 or 8, leaving at least
    a factor of 2 for the caller's own resize, and a WebP is
    decoded at the reduced size. Other formats are opened
    whole. A stream is read into memory first. This
    function form applies to every format.

  * `:autorotate` is a boolean value indicating if
    the image should be rotated according to the orientation
    data stored in the image metadata. The default is
    `false`.

  #### WEBP options

  * `:scale` will scale the image on load. The value is
    a number greater than `0` and less than or equal
    to `1024` with a default of `1` meaning no scaling
    on load. Numbers less than `1.0` scale the image down
    so that a scale of `0.5` will halve the image size on
    load.

  * `:page` indicates the first page to be loaded. The
    value is in the range `0..100_000` with a default
    value of `0`. This parameter is useful on animated images.

  * `:pages` indicates the number of pages to load.
    The value must be between `-1` and `100_000`. The default
    value is `1`.  A value of `-1` would load all the available
    pages which is useful if you want to keep the animation of
    the input image. The atom `:all` can be used in place of
    `-1` to indicate all pages should be loaded.

  #### TIFF options

  * `:autorotate` is a boolean value indicating if
    the image should be rotated according to the orientation
    data stored in the image metadata. The default is
    `false`.

  * `:page` indicates the first page to be loaded. The
    value is in the range `0..100_000` with a default
    value of `0`. This parameter is useful on animated images.

  * `:pages` indicates the number of pages to load.
    The value must be between `-1` and `100_000`. The default
    value is `1`.  A value of `-1` would load all the available
    pages which is useful if you want to keep the animation of
    the input image. The atom `:all` can be used in place of
    `-1` to indicate all pages should be loaded.

  #### GIF options

  * `:page` indicates the first page to be loaded. The
    value is in the range `0..100_000` with a default
    value of `0`. This parameter is useful on animated images.

  * `:pages` indicates the number of pages to load.
    The value must be between `-1` and `100_000`. The default
    value is `1`.  A value of `-1` would load all the available
    pages which is useful if you want to keep the animation of
    the input image. The atom `:all` can be used in place of
    `-1` to indicate all pages should be loaded.

  #### PNG options

  * There are no PNG-specific image loading
    options.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> Image.shape(image)
      {300, 328, 3}

  """
  @doc subject: "Load and save"

  @spec open!(path_or_stream_or_binary :: image_data(), options :: Open.image_open_options()) ::
          Vimage.t() | no_return()
  def open!(path_or_stream_or_binary, options \\ []) do
    case open(path_or_stream_or_binary, options) do
      {:ok, image} -> image
      {:error, %Image.Error{} = error} -> raise error
    end
  end

  @doc """
  Returns an image created from an SVG string.

  ### Arguments

  * `svg` is an SVG string.

  * `options` is a keyword list of options.

  ### Options

  * `:access` is the file access mode, either `:random`
    or `:sequential`. The default is `:random`.
    When `:sequential`, `Image` (via `Vix`) is able
    to support streaming transformations and optimise
    memory usage more effectively. However `:sequential`
    also means that some operations cannot be completed
    because they would require non-sequential access to
    the image. In these cases, `:random` access is required.

  * `:fail_on` sets the error level at which image
    loading and decoding will stop. The default is `:none`.
    Each error state implies all the states before it such
    that `:error` implies also `:truncated`.

  * `:scale` will scale the image on load. The value is
    a number greater than `0` and less than or equal
    to `1024` with a default of `1.0` meaning no scaling
    on load. Numbers less than `1.0` scale the image down
    so that a scale of `0.5` will halve the image size on
    load.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> svg = "<svg width='30' height='20' xmlns='http://www.w3.org/2000/svg'><rect width='30' height='20' fill='blue'/></svg>"
      iex> {:ok, image} = Image.from_svg(svg)
      iex> Image.shape(image)
      {30, 20, 4}

  """
  @doc subject: "Load and save", since: "0.32.0"

  @spec from_svg(svg :: binary(), options :: Open.image_open_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def from_svg(svg, options \\ [])

  def from_svg(svg, options) when is_binary(svg) do
    case Operation.svgload_buffer(svg, options) do
      {:ok, {image, _flags}} -> {:ok, image}
      {:error, reason} -> {:error, reason}
    end
  end

  def from_svg(svg, _options) do
    invalid_argument(:from_svg, "svg", svg, "a binary containing SVG markup")
  end

  @doc """
  Returns an image created from an SVG string or
  raises an exception.

  ### Arguments

  * `svg` is an SVG string.

  * `options` is a keyword list of options.

  ### Options

  * `:access` is the file access mode, either `:random`
    or `:sequential`. The default is `:random`.
    When `:sequential`, `Image` (via `Vix`) is able
    to support streaming transformations and optimise
    memory usage more effectively. However `:sequential`
    also means that some operations cannot be completed
    because they would require non-sequential access to
    the image. In these cases, `:random` access is required.

  * `:fail_on` sets the error level at which image
    loading and decoding will stop. The default is `:none`.
    Each error state implies all the states before it such
    that `:error` implies also `:truncated`.

  * `:scale` will scale the image on load. The value is
    a number greater than `0` and less than or equal
    to `1024` with a default of `1.0` meaning no scaling
    on load. Numbers less than `1.0` scale the image down
    so that a scale of `0.5` will halve the image size on
    load.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> svg = "<svg width='30' height='20' xmlns='http://www.w3.org/2000/svg'><rect width='30' height='20' fill='blue'/></svg>"
      iex> image = Image.from_svg!(svg)
      iex> Image.shape(image)
      {30, 20, 4}

  """
  @doc subject: "Load and save", since: "0.32.0"

  @spec from_svg!(svg :: binary(), options :: Open.image_open_options()) ::
          Vimage.t() | no_return()

  def from_svg!(svg, options \\ []) do
    case from_svg(svg, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns an image created from an in-memory binary representation
  of an image.

  The binary must be a complete formatted image such as that
  returned from `File.read!/1`.

  ### Arguments

  * `binary` is a binary representation of a formatted image
    including `.jpg`, `.png`, `.webp` and `.svg` binary data.

  * `options` is a keyword list of options.

  ### Options

  * The options are those of `Image.open/2`.

  > #### Note {: .info}
  >
  > This function is typically *not* the best way to open
  > an image. It requires that the entire image
  > is already loaded into memory which, for most use cases,
  > doest not scale well and consumes far more memory than
  > necessary.
  >
  > Since `libvips` is a streaming on-demand architecture,
  > it is most likely that a simple `Image.open/2` call will
  > deliver better resource utilitsation and equal or better
  > performance.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> binary = File.read!("./test/support/images/Kip_small.jpg")
      iex> {:ok, image} = Image.from_binary(binary)
      iex> Image.shape(image)
      {300, 328, 3}

  """
  @doc subject: "Load and save", since: "0.7.0"

  @spec from_binary(binary :: binary(), options :: Open.image_open_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def from_binary(binary, options \\ [])

  def from_binary(binary, options) when is_binary(binary) do
    open_shrunk(binary, options, &binary_source/2)
  end

  def from_binary(binary, _options) do
    invalid_argument(:from_binary, "binary", binary, "a binary")
  end

  defp binary_source(binary, options) do
    with {:ok, options} <- Options.Open.validate_options(options) do
      case VipsImage.new_from_buffer(binary, options) do
        {:ok, image} -> {:ok, image}
        {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :from_binary)}
      end
    end
  end

  @doc """
  Returns an image created from an in-memory binary representation
  of an image or raises an exception.

  * `binary` is a binary representation of a formatted image
    including `.jpg`, `.png`, `.webp` and `.svg` binary data.

  ### Arguments

  * `binary` is a binary representation of a formatted image.

  * `options` is a keyword list of options.

  ### Options

  * The options are those of `Image.open/2`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> binary = File.read!("./test/support/images/Kip_small.jpg")
      iex> image = Image.from_binary!(binary)
      iex> Image.shape(image)
      {300, 328, 3}

  """
  @doc subject: "Load and save", since: "0.25.0"

  @spec from_binary!(binary :: binary(), options :: Open.image_open_options()) ::
          Vimage.t() | no_return()

  def from_binary!(binary, options \\ []) do
    case from_binary(binary, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  if match?({:module, _module}, Code.ensure_compiled(Kino)) do
    @kino_bands 3
    @kino_format :VIPS_FORMAT_UCHAR

    @doc """
    Returns an image from a [Kino](https://hex.pm/packages/kino) image
    input.

    ### Arguments

    * `image` is a a map returned from `Kino.Input.read(image)`
      via a `Kino.Input.image/1` input field. The data will have
      the following fields:

      * `:file_ref` which contains a file reference to the image. It can be dereferenced
        into a path with `Kino.Input.file_path/1`.

      * `:width` which is the width of the image in pixels.

      * `:height` which is the height of the image in pixels.

      * `:format` which is the image band format which must be `:rgb` or `:png`.

    * `options` is a keyword list of options.

    ### Options

    * The options are those of `Image.open/2`. They apply only to a
      `:png` image, which is opened with `Image.open/2`.

    ### Notes

    * This function is only defined when the optional dependency
      `:kino` (v0.11.0 or later) is configured in `mix.exs`.

    * For image type of `:rgb`, the image is required to contain raw pixel data
      that is in unsigned 8-bit rgb format.

    * For image type of `:png`, the image can by any format and it will be
      opened with `Image.open/2`. Any options are passed to `Image.open/2`.

    ### Returns

    * `{:ok, image}`, or

    * `{:error, reason}`.

    ### Example

    In a Livebook, with an image input field defined:

        image_input = Kino.Input.image("Upload an image")

        # After the user uploads an image
        kino_image = Kino.Input.read(image_input)
        {:ok, image} = Image.from_kino(kino_image)

    """
    @doc since: "0.27.0"

    @spec from_kino(image :: kino_image(), options :: Keyword.t()) ::
            {:ok, Vimage.t()} | {:error, error()}

    def from_kino(kino_image, options \\ [])

    def from_kino(%{file_ref: ref, width: width, height: height, format: :rgb}, _options) do
      file_path = Kino.Input.file_path(ref)

      case File.read(file_path) do
        {:ok, binary} ->
          VipsImage.new_from_binary(binary, width, height, @kino_bands, @kino_format)

        {:error, reason} ->
          {:error, Image.Error.wrap(reason, operation: :from_kino, path: file_path)}
      end
    end

    def from_kino(%{file_ref: ref, format: :png}, options) do
      file_path = Kino.Input.file_path(ref)
      open(file_path, options)
    end

    @doc """
    Returns an image from a [Kino](https://hex.pm/packages/kino) image
    input or raises an exception.

    ### Arguments

    * `image` is a a map returned from `Kino.Input.read(image)`
      via a `Kino.Input.image/1` input field. The data will have
      the following fields:

      * `:file_ref` which contains a file reference to the image. It can be dereferenced
        into a path with `Kino.Input.file_path/1`.

      * `:width` which is the width of the image in pixels.

      * `:height` which is the height of the image in pixels.

      * `:format` which is the image band format which must be `:rgb` or `:png`.

    * `options` is a keyword list of options.

    ### Options

    * `options` is a keyword list of options.

    ### Options

    * The options are those of `Image.open/2`. They apply only to a
      `:png` image, which is opened with `Image.open/2`.

    ### Notes

    * This function is only defined when the optional dependency
      `:kino` (v0.11.0 or later) is configured in `mix.exs`.

    * For image type of `:rgb`, the image is required to contain raw pixel data
      that is in unsigned 8-bit rgb format.

    * For image type of `:png`, the image can by any format and it will be
      opened with `Image.open/2`. Any options are passed to `Image.open/2`.

    ### Returns

    * `image`, or

    * raises an exception.

    ### Example

    In a Livebook, with an image input field defined:

        image_input = Kino.Input.image("Upload an image")

        # After the user uploads an image
        kino_image = Kino.Input.read(image_input)
        image = Image.from_kino!(kino_image)

    """
    @doc since: "0.27.0"

    @spec from_kino!(image :: kino_image(), options :: Keyword.t()) ::
            Vimage.t() | no_return()

    def from_kino!(%{file_ref: _ref, format: format} = image, options \\ [])
        when format in [:rgb, :png] do
      case from_kino(image, options) do
        {:ok, image} -> image
        {:error, reason} -> raise Image.Error, reason
      end
    end
  end

  @doc """
  Write an image to a file, a stream, an enumerable or
  to memory.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `image_path` is the file system path to an image
    file. It may also be a stream created with
    `File.stream!/3` or with `Stream.resource/3`, a
    `t:Plug.Conn.t/0` if `Plug` is configured or lastly,
    it can also be `:memory` in which case the image is
    written to a binary.

  * `options` is a keyword list of options. The default is
    `[]`.

  ### Options

  The available options depends on the type of image
  file being opened.

  #### All image types

  * `:strip_metadata` is a boolean indicating if all metadata
    is to be stripped from the image. The default is `false`.
    The gain map of an UltraHDR image is image data rather than
    metadata, so it is kept and the HDR rendition survives. Use
    `Image.GainMap.remove/1` to save without it. An ICC profile
    that the image needs to be shown in the right colors, such as
    one of Display P3, is kept too. Use `Image.to_colorspace/2`
    to convert to `:srgb` and save without it. The orientation is
    removed, so turn a photo upright with `Image.autorotate/1` first.

  * `:background` is the background color used to fill
    any transparent areas of the image when saving to a
    format that does not support an alpha band (such as
    JPEG). If not specified, transparent areas are
    flattened onto black. The value may be any color
    accepted by `Image.Pixel.to_pixel/2`: a `Color` struct,
    a hex string (`"#ff0000"`), a CSS named color
    (`:misty_rose`, `"rebeccapurple"`) or a list of
    numbers (`[255, 0, 0]`). It may also be `:average`,
    in which case the average color of the image is used.

    The alpha band is stripped from the color.

    Note that it has no effect on alpha-preserving formats
    such as PNG or WebP, where transparency is written as-is.

  * `:quality` which influences image compression and
    is a integer in the range `1..100`. The default for
    most image formats is `75`. For HEIF files the default
    is `50`. For PNG files the `:quality` option is the quality
    of the palette quantisation when the image is written as a
    palette (`lossy: true` or `minimize_file_size: true`), where a
    lower quality keeps fewer colours; it is otherwise ignored.

  * `:lossy` is a boolean. On WebP and AVIF, `false`
    forces a lossless wire format (`lossless: true`); `true`
    keeps the default lossy encoder. On PNG, `true` enables
    palette quantisation (lossy 8-bit PNG); `false` is the
    default unquantised mode. JPEG, GIF, TIFF, and HEIF do
    not accept this option.

  * `:chroma_subsampling` selects the chroma layout for
    encoders that support sub-sampling. One of `:auto`
    (default), `:on` (4:2:0 — smaller files, fine for
    photographs), or `:off` (4:4:4 — full chroma resolution,
    needed for sharp text or vibrant solid colours).
    Supported on JPEG and AVIF.

  ### Streaming images and :memory images

  * `:suffix` must be specified so that the image is written
    in the correct format. For example: `suffix: ".jpg"`. For a
    `t:File.Stream.t/0` whose path has a file extension the
    suffix is inferred from the extension when the option is
    not given.

  * A TIFF or HEIF is written to memory first and then to the
    stream or `t:Plug.Conn.t/0` as one binary, since their
    savers cannot write to a stream.

  #### JPEG images

  * `:progressive` is a boolean indicating if the image
    should be interleaved rather than baseline. Progressive
    has the advantage of perceived time for the initial
    image load and the cost of multiple decoding passes on
    the client. For many applications `:progressive` is
    to be preferred but validation of this assumption for
    specific use cases is required.

  * `:minimize_file_size` is a boolean indicating whether
    to apply a number of techniques to minimise the file
    size of the jpeg file at the cost of additional time to
    save the image. All metadata will also be removed except
    the gain map of an UltraHDR image, as with `:strip_metadata`.
    With libvips 8.18 an UltraHDR image is written without the
    size-reducing encoder options, which that version's UltraHDR
    saver does not support; remove the gain map first with
    `Image.GainMap.remove/1` for the smallest SDR file.

  * `:icc_profile` indicates the icc profile to be attached
    to the output image. The value may be an inbuilt profile
    (`:none`, `:srgb`, `:cmyk`, `:p3`, `:adobe_rgb`,
    `:apple_rgb`), the name of an icc
    profile in the systems profile directory or a full path
    to an icc profile file. The default is to use the icc
    profile of the input image if there is one.

  #### PNG images

  * `:progressive` which has the same meaning and values
      as for JPEG images.

  * `:minimize_file_size` is a boolean indicating whether
    to apply a number of techniques to minimise the file
    size of the `png` file at the cost of additional time to
    save the image. All metadata will also be removed.

  * `:compression`  is the compression factor which is an
    integer in the range `1..9`. The default is `6`.

  * `:effort` is an integer to adjust the level of CPU
    effort to reduce the file size. The value must be in the
    range `1..10`, the default is `7`.

  * `:icc_profile` indicates the icc profile to be attached
    to the output image. The value may be an inbuilt profile
    (`:none`, `:srgb`, `:cmyk`, `:p3`, `:adobe_rgb`,
    `:apple_rgb`), the name of an icc
    profile in the systems profile directory or a full path
    to an icc profile file. The default is to use the icc
    profile of the input image if there is one.

  #### WEBP images

  * `:minimize_file_size` is a boolean which is most useful
    on animated `WebP`. It enables mixed encoding and optimise
    the file for minimum size at the cost of additional time
    to save the image. All metadata will also be removed.
    Using this parameter on a non-animated `webp` file will
    only remove the metadata as `:strip_metadata` would do.

  * `:effort` is an integer to adjust the level of CPU
    effort to reduce the file size.
    The value must be in the range `1..10`, the default
    is `7`.

  * `:icc_profile` indicates the icc profile to be attached
    to the output image. The value may be an inbuilt profile
    (`:none`, `:srgb`, `:cmyk`, `:p3`, `:adobe_rgb`,
    `:apple_rgb`), the name of an icc
    profile in the systems profile directory or a full path
    to an icc profile file. The default is to use the icc
    profile of the input image if there is one.

  #### GIF images

  * `:interframe_maxerror` Maximum inter-frame error for transparency.
    The value must be in the range `0..32`.
    The default is `0`.
    By increasing this value, the encoder will try to take advantage
    from temporal redundancy between neighboring frames by enabling
    higher compression rates.

  * `:effort` is an integer to adjust the level of CPU
    effort to reduce the file size.
    The value must be in the range `1..10`, the default
    is `7`.

  #### HEIF/HEIC and AVIF images

  * `:compression` is the compression strategy to
    be applied. The allowable values are `:hevc`,
    and `:av1` for HEIF/HEIC files, and `:avc`, `:av1`
    and `:jpeg` for AVIF files.

  * `:effort` is an integer to adjust the level of CPU
    effort to reduce the file size.
    The value can be in the range `1..10`, the default is
    `5`.

  * `:minimize_file_size` is a boolean indicating whether
    to apply a number of techniques to minimise the file
    size of the `heif` file at the cost of additional time to
    save the image. All metadata will also be removed.

  #### JPEG XL images

  Writing JPEG XL needs a libvips built with libjxl, which the
  precompiled libvips is not; see `Image.encodes?/1`.

  * `:quality` is an integer in the range `1..100`. The
    default is `75`.

  * `:lossy` is a boolean. `false` writes a lossless image and
    ignores `:quality`. The default is `true`.

  * `:effort` is an integer to adjust the level of CPU
    effort to reduce the file size. The value must be in the
    range `1..10`, the default is `7`.

  * `:minimize_file_size` removes all metadata, as
    `:strip_metadata` does.

  `:icc_profile` is not accepted, since the libvips JPEG XL
  saver does not embed a profile it is given. The image's own
  profile is embedded unless metadata is stripped.

  #### JPEG 2000 images

  A path ending in `.jp2`, or `suffix: ".jp2"`, writes a JP2
  file. Writing JPEG 2000 needs a libvips built with OpenJPEG,
  which the precompiled libvips is not; see `Image.encodes?/1`.
  The libvips JPEG 2000 saver writes no metadata and no color
  profile, so `:icc_profile` is not accepted.

  * `:quality` is an integer in the range `1..100`. The
    default is `48`.

  * `:lossy` is a boolean. `false` writes a lossless image and
    ignores `:quality`. The default is `true`.

  * `:chroma_subsampling` is `:on`, `:off` or `:auto`, as for
    JPEG images. The default is `:off`. `:auto` subsamples an
    sRGB image without alpha written below `quality: 90`.

  ### TIFF options

  * `:pyramid` is a boolean indicating whether to write the
    image as an
    [image pyramid](https://en.wikipedia.org/wiki/Pyramid_(image_processing)).

  * `:compression` is one of `:none` (the default), `:lzw`,
    `:deflate`, `:packbits`, `:jpeg`, `:webp`, `:zstd`, `:jp2k` or
    `:ccittfax4`. `:quality` sets the quality of `:jpeg`, `:webp`
    and `:jp2k`. A compression that libvips was built without, such
    as `:zstd` or `:jp2k` in some builds, returns an error, and so
    does `:ccittfax4` for an image of more than one bit per sample.

  ### ICO images

  A path ending in `.ico`, or `suffix: ".ico"`, writes a Windows
  icon file through `to_ico/2`, since libvips has no ICO saver.
  `:sizes` is the only option; see `to_ico/2`.

  ### Merging image type options

  Options can also be grouped under an option key
  for each known image type. For example:

      Image.write(image, image_path, minimize_file_size: true,
        png: [compression: 7, lossy: true],
        jpg: [quality: 70],
        webp: [quality: 5])

  When validating options, the options applicable to the
  image type of `image_path` are merged into the rest of
  the supplied options.

  The valid image type option keys are `:jpg`, `:png`,
  `:gif`, `:tif`, `:webp`, `:heif`, `:avif`, `:jxl` and `:jp2`.

  This makes it easier to define a general purpose image
  processing pipeline that can still apply specific
  options when writing the image file.

  ### Returns

  * `{:ok, image}`, or `{:ok, binary}` if the destination is
    `:memory`) or `{:ok, conn}` if the destination is a `t:Plug.Conn.t/0`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(5, 5, color: :red)
      iex> {:ok, binary} = Image.write(image, :memory, suffix: ".png")
      iex> is_binary(binary)
      true

  """
  if match?({:module, _module}, Code.ensure_compiled(Plug)) do
    @spec write(
            image :: Vimage.t(),
            image_path :: Path.t() | Plug.Conn.t() | Enumerable.t() | File.Stream.t() | :memory,
            options :: Options.Write.image_write_options()
          ) ::
            {:ok, Vimage.t()} | {:ok, binary()} | {:ok, Plug.Conn.t()} | {:error, error()}
  else
    @spec write(
            image :: Vimage.t(),
            image_path :: Path.t() | Enumerable.t() | File.Stream.t() | :memory,
            options :: Options.Write.image_write_options()
          ) ::
            {:ok, Vimage.t()} | {:ok, binary()} | {:error, error()}
  end

  @doc subject: "Load and save"
  def write(image, image_path, options \\ [])

  def write(%Vimage{} = image, destination, options) do
    if ico_destination?(destination, options) do
      write_ico(image, destination, options)
    else
      write_image(image, destination, options)
    end
  end

  defp write_image(%Vimage{} = image, image_path, options) when is_binary(image_path) do
    [path | _open_options] = split_path = String.split(image_path, "[", parts: 2)

    with {:ok, converted} <- convert_for_format(image, Path.extname(path)),
         {:ok, options} <- Options.Write.validate_options(converted, image_path, options),
         {:ok, _written} <- write_path(split_path, converted, options) do
      {:ok, image}
    end
  end

  if match?({:module, _module}, Code.ensure_compiled(Plug)) do
    defp write_image(%Vimage{} = image, %Plug.Conn{} = conn, options) do
      with {:ok, image} <- convert_for_format(image, options[:suffix]),
           {:ok, options} <- Options.Write.validate_options(image, options, :require_suffix) do
        {suffix, options} = Keyword.pop(options, :suffix)

        with {:ok, chunks} <- encoded_chunks(image, suffix, options) do
          send_chunks(chunks, conn)
        end
      end
    end
  end

  defp write_image(%Vimage{} = image, %module{} = stream, options)
       when module in [File.Stream, Stream] do
    options = maybe_infer_suffix(stream, options)

    with {:ok, converted} <- convert_for_format(image, options[:suffix]),
         {:ok, options} <- Options.Write.validate_options(converted, options, :require_suffix) do
      case write_stream(converted, stream, options) do
        :ok -> {:ok, image}
        other -> other
      end
    end
  end

  defp write_image(%Vimage{} = image, :memory, options) do
    with {:ok, image} <- convert_for_format(image, options[:suffix]),
         {:ok, options} <- Options.Write.validate_options(image, options, :require_suffix) do
      {suffix, options} = Keyword.pop(options, :suffix)
      options = suffix <> loader_options(options)

      case VipsImage.write_to_buffer(image, options) do
        {:ok, binary} -> {:ok, binary}
        {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :write)}
      end
    end
  end

  if match?({:module, _module}, Code.ensure_compiled(Plug)) do
    defp send_chunks(chunks, conn) do
      result =
        Enum.reduce_while(chunks, conn, fn chunk, conn ->
          case Plug.Conn.chunk(conn, chunk) do
            {:ok, conn} ->
              {:cont, conn}

            {:error, :closed} ->
              {:halt, {:error, Image.Error.wrap(:closed, operation: :write)}}
          end
        end)

      with %Plug.Conn{} <- result do
        {:ok, result}
      end
    end
  end

  # A GIF cannot hold an ICC profile, so an image that needs one is converted
  # to sRGB. Every other format that is written holds it.
  #
  # A JPEG has no alpha band, so the parts of the image that are transparent are
  # hidden, and neither its gain map nor its previews may show them.
  defp convert_for_format(image, suffix) when is_binary(suffix) do
    suffix = String.downcase(suffix)

    cond do
      suffix == ".gif" -> ICCProfile.to_srgb(image)
      suffix in [".jpg", ".jpeg"] and has_alpha?(image) -> hide_transparent(image)
      true -> {:ok, image}
    end
  end

  defp convert_for_format(image, _suffix) do
    {:ok, image}
  end

  defp hide_transparent(image) do
    with {:ok, image} <- readable_twice(image) do
      without_transparent({:ok, image}, image)
    end
  end

  # A File.Stream carries its path, so the image type can be inferred
  # from the path extension when no :suffix option is given.
  defp maybe_infer_suffix(%File.Stream{path: path}, options) when is_binary(path) do
    case Path.extname(path) do
      "" -> options
      extname -> Keyword.put_new(options, :suffix, extname)
    end
  end

  defp maybe_infer_suffix(_stream, options) do
    options
  end

  # A path ending in `.ico`, or any other destination with an `.ico`
  # suffix (inferred from a `File.Stream`'s path when not given).
  defp ico_destination?(destination, _options) when is_binary(destination) do
    path =
      destination
      |> String.split("[", parts: 2)
      |> hd()

    ico_suffix?(Path.extname(path))
  end

  defp ico_destination?(destination, options) when is_list(options) do
    options = maybe_infer_suffix(destination, options)
    ico_suffix?(Keyword.get(options, :suffix))
  end

  defp ico_destination?(_destination, _options) do
    false
  end

  defp ico_suffix?(suffix) when is_binary(suffix) do
    String.downcase(suffix) == ".ico"
  end

  defp ico_suffix?(_suffix) do
    false
  end

  defp write_ico(image, destination, options) do
    options = Keyword.delete(options, :suffix)

    with {:ok, ico} <- to_ico(image, options) do
      deliver_ico(ico, image, destination)
    end
  end

  defp deliver_ico(ico, image, path) when is_binary(path) do
    case File.write(path, ico) do
      :ok -> {:ok, image}
      {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :write, path: path)}
    end
  end

  defp deliver_ico(ico, _image, :memory) do
    {:ok, ico}
  end

  if match?({:module, _module}, Code.ensure_compiled(Plug)) do
    defp deliver_ico(ico, _image, %Plug.Conn{} = conn) do
      case Plug.Conn.chunk(conn, ico) do
        {:ok, conn} -> {:ok, conn}
        {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :write)}
      end
    end
  end

  defp deliver_ico(ico, image, stream) do
    [ico]
    |> Stream.into(stream)
    |> Stream.run()

    {:ok, image}
  end

  defp write_stream(image, stream, options) do
    {suffix, options} = Keyword.pop(options, :suffix)

    with {:ok, chunks} <- encoded_chunks(image, suffix, options) do
      chunks
      |> Stream.into(stream)
      |> Stream.run()
    end
  rescue
    e in Vix.Vips.Image.Error ->
      {:error, Image.Error.wrap(e.message, operation: :write)}
  end

  defp write_path([image_path], image, options) do
    case VipsImage.write_to_file(image, image_path, options) do
      :ok -> {:ok, image}
      {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :write, path: image_path)}
    end
  end

  defp write_path([image_path, _open_options], image, options) do
    case VipsImage.write_to_file(image, image_path, options) do
      :ok -> {:ok, image}
      {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :write, path: image_path)}
    end
  end

  if Code.ensure_loaded?(Req) do
    @default_req_timeout 5000

    # `:timeout`, and the options of `open/2`.
    @req_stream_options [:timeout, :access, :fail_on, :gain_map, :page, :pages, :scale, :shrink]

    @doc """
    Opens an image as a stream from a URL that will be retrieved
    by [Req](https://github.com/wojtekmach/req) request.

    The request runs in a task under `Image.TaskSupervisor` (see
    `Image.Supervisor`), which relays the response body to the caller,
    where it is opened as a streaming image. A request that fails
    inside Req or Finch, such as a redirect to a location they cannot
    request, returns an error instead of exiting the caller. Only the
    messages the task sends are received, so the caller's other
    messages stay in its mailbox.

    ### Arguments

    * `url_or_request` is an `http` or `https` URL of an image, as a
      string or a `t:URI.t/0`, or a `t:Req.Request.t/0`.

    * `options` is a keyword list of options.

    ### Options

    * `:timeout` is a non-negative integer number of milliseconds, or
      `:infinity`, to wait for each chunk of the response body. If it is
      exceeded an error is returned. The wait for the response itself is
      bounded by Req's own timeouts and retries instead, so a request that
      fails after retrying returns Req's error. Pass a `t:Req.Request.t/0` with `:retry` or
      `:receive_timeout` set to change those. The default is
      #{@default_req_timeout} milliseconds.

    * Any option of `Image.open/2`, with the same default. For example,
      `fail_on: :truncated` refuses a JPEG, PNG or GIF that is cut short
      at its source, which otherwise opens with part of it missing. The
      error may be returned here, or by whatever first reads the pixels.

    ### Returns

    * `{:ok, image}`, or

    * `{:error, %Image.Error{reason: :invalid_argument}}` when
      `url_or_request` is not an http or https URL or a
      `t:Req.Request.t/0`, or the URL's host or port cannot be connected
      to (a host other than an IP address or ASCII letters, digits,
      `.`, `-`, `_` and `~`, or a port outside `0..65535`), or when
      `options` is not a keyword list, or

    * `{:error, %Image.Error{reason: :invalid_option}}` when
      `:timeout` is not a non-negative integer or `:infinity`, or an
      option is unknown or has an invalid value, or

    * `{:error, %Image.Error{reason: :http_error, value: status}}` when
      the response status is not 200, or is 200 with an empty body, or

    * `{:error, %Image.Error{reason: :request_failed, value: exception}}`
      when the request fails, including partway through the body, or the
      URL of a `t:Req.Request.t/0` is not one Req can request. The
      value is the exception where one is known, or the exit reason, or

    * `{:error, %Image.Error{reason: :timed_out}}` when a chunk of the
      body does not arrive within `:timeout`, or

    * `{:error, %Image.Error{reason: :not_started}}` when
      `Image.TaskSupervisor` is not running, or

    * `{:error, reason}` when the image cannot be opened.

    ### Example

        url = "https://files.amoi.no/dog.webp"
        Image.from_req_stream(url)
        {:ok, %Vix.Vips.Image{ref: #Reference<0.3575018002.2188509222.143025>}}

    """
    @doc since: "0.61.0"

    @spec from_req_stream(
            url_or_request :: binary() | URI.t() | Req.Request.t(),
            options :: Keyword.t()
          ) ::
            {:ok, image :: Vimage.t()} | {:error, error()}

    def from_req_stream(url_or_request, options \\ []) do
      case req_stream(url_or_request, options) do
        {:ok, image, _response} -> {:ok, image}
        {:error, _reason} = error -> error
      end
    end

    @doc """
    Opens an image as a stream from a URL that will be retrieved
    by [Req](https://github.com/wojtekmach/req) request, and returns
    the HTTP response alongside it.

    This is `from_req_stream/2` for a caller that also needs the
    response's status and headers, such as its `etag` or
    `last-modified`, without making a second request.

    ### Arguments

    * `url_or_request` is an `http` or `https` URL of an image, as a
      string or a `t:URI.t/0`, or a `t:Req.Request.t/0`.

    * `options` is a keyword list of options.

    ### Options

    * `:timeout` is a non-negative integer number of milliseconds, or
      `:infinity`, to wait for each chunk of the response body. If it is
      exceeded an error is returned. The wait for the response itself is
      bounded by Req's own timeouts and retries instead, so a request that
      fails after retrying returns Req's error. Pass a `t:Req.Request.t/0` with `:retry` or
      `:receive_timeout` set to change those. The default is
      #{@default_req_timeout} milliseconds.

    * Any option of `Image.open/2`, with the same default. For example,
      `fail_on: :truncated` refuses a JPEG, PNG or GIF that is cut short
      at its source, which otherwise opens with part of it missing. The
      error may be returned here, or by whatever first reads the pixels.

    ### Returns

    * `{:ok, image, response}` where `response` is the
      `t:Req.Response.t/0` with its `:body` set to `nil`, since the body
      has been streamed into the image, or

    * `{:error, reason}` as for `from_req_stream/2`.

    ### Example

        url = "https://files.amoi.no/dog.webp"
        {:ok, image, response} = Image.from_req_stream_with_response(url)
        Req.Response.get_header(response, "etag")
        ["\"f068a33c4c0686db3537d3e7996d0cec\""]

    """
    @doc since: "1.1.0"

    @spec from_req_stream_with_response(
            url_or_request :: binary() | URI.t() | Req.Request.t(),
            options :: Keyword.t()
          ) ::
            {:ok, image :: Vimage.t(), response :: Req.Response.t()} | {:error, error()}

    def from_req_stream_with_response(url_or_request, options \\ []) do
      url_or_request
      |> req_stream(options)
      |> Image.Error.put_operation(:from_req_stream_with_response)
    end

    # The request runs in a task under `Image.TaskSupervisor`, not in the
    # caller, because Req and Finch can exit the process that makes the
    # request: a redirect to a malformed location, or a pool timeout,
    # crashes a process linked to it. The task relays the body to the
    # caller as messages tagged with a reference, and the caller monitors
    # it, so any failure is returned as an error.
    defp req_stream(url_or_request, options) do
      with {:ok, url_or_request} <- validate_req_source(url_or_request),
           {:ok, options} <-
             Image.Error.check_known_options(options, @req_stream_options, :from_req_stream),
           {:ok, timeout} <- validate_req_timeout(options),
           {:ok, open_options} <- validate_req_open_options(options),
           {:ok, worker} <- start_req_worker(url_or_request) do
        await_req_response(worker, timeout, open_options)
      end
    end

    # Checked before the request is made, so that a wrong option costs none.
    # The options are returned as given, since `open/2` validates them again.
    defp validate_req_open_options(options) do
      options
      |> Keyword.delete(:timeout)
      |> check_open_options()
      |> Image.Error.put_operation(:from_req_stream)
    end

    defp check_open_options(open_options) do
      {gain_map, loader_options} = Keyword.pop(open_options, :gain_map, :keep)

      with {:ok, _gain_map} <- validate_gain_map_option(gain_map),
           {:ok, _loader_options} <- Options.Open.validate_options(loader_options) do
        {:ok, open_options}
      end
    end

    # A string or URI whose scheme, host or port Req cannot use is reported
    # as an invalid argument before any request is made. The URL of a
    # request is not checked, since its steps can still set or rewrite it,
    # as those of a plugin for `s3://` URLs do. Anything that fails once the
    # request is under way is reported as :request_failed by the task.
    defp validate_req_source(%Req.Request{} = request) do
      {:ok, request}
    end

    defp validate_req_source(%URI{} = url) do
      check_req_uri(url, url)
    end

    # URI.parse/1 accepts whitespace and control characters, which are
    # never valid in a URL, so they are refused first.
    defp validate_req_source(url) when is_binary(url) do
      if Regex.match?(~r/[\s\x00-\x1f\x7f]/u, url) do
        {:error, invalid_req_source(url)}
      else
        url
        |> URI.parse()
        |> check_req_uri(url)
      end
    end

    defp validate_req_source(other) do
      {:error, invalid_req_source(other)}
    end

    # URI.parse/1 leaves the port nil when it cannot read it, so a nil
    # port is refused along with one out of range.
    defp check_req_uri(%URI{scheme: scheme, host: host, port: port}, source)
         when scheme in ["http", "https"] and is_binary(host) and port in 0..65_535 do
      if valid_req_host?(host) do
        {:ok, source}
      else
        {:error, invalid_req_source(source)}
      end
    end

    defp check_req_uri(_uri, source) do
      {:error, invalid_req_source(source)}
    end

    # A host name of ASCII letters, digits, `.`, `-`, `_` and `~`, or an
    # IP address.
    defp valid_req_host?(host) do
      Regex.match?(~r/\A[A-Za-z0-9._~-]+\z/, host) or
        match?({:ok, _address}, :inet.parse_address(String.to_charlist(host)))
    end

    defp invalid_req_source(value) do
      %Image.Error{
        reason: :invalid_argument,
        value: value,
        operation: :from_req_stream,
        message:
          "Expected an http or https URL, or a Req.Request, for the image stream. " <>
            "Found #{inspect(value)}"
      }
    end

    defp validate_req_timeout(options) do
      options
      |> Keyword.get(:timeout, @default_req_timeout)
      |> check_req_timeout()
    end

    defp check_req_timeout(:infinity) do
      {:ok, :infinity}
    end

    defp check_req_timeout(timeout) when is_integer(timeout) and timeout >= 0 do
      {:ok, timeout}
    end

    defp check_req_timeout(timeout) do
      {:error,
       %Image.Error{
         reason: :invalid_option,
         value: {:timeout, timeout},
         operation: :from_req_stream,
         message:
           "Expected :timeout to be a non-negative integer or :infinity. Found #{inspect(timeout)}"
       }}
    end

    defp start_req_worker(url_or_request) do
      if is_nil(Process.whereis(Image.TaskSupervisor)) do
        {:error, req_not_started()}
      else
        caller = self()
        tag = make_ref()

        Image.TaskSupervisor
        |> Task.Supervisor.start_child(fn -> run_req_worker(url_or_request, caller, tag) end)
        |> monitor_req_worker(tag)
      end
    end

    defp monitor_req_worker({:ok, pid}, tag) do
      {:ok, {pid, Process.monitor(pid), tag}}
    end

    defp monitor_req_worker({:error, reason}, _tag) do
      {:error, req_failed(reason)}
    end

    defp req_not_started do
      %Image.Error{
        reason: :not_started,
        operation: :from_req_stream,
        message:
          "Image.TaskSupervisor is not running. Start the :image application, " <>
            "or add Image.Supervisor to your supervision tree"
      }
    end

    # Runs in the task, which Req sends the body to as messages. Exiting
    # with `:shutdown` also stops the linked Finch process of each attempt
    # Req made, whose body may not have been read.
    defp run_req_worker(url_or_request, caller, tag) do
      monitor = Process.monitor(caller)

      url_or_request
      |> request_in_worker()
      |> relay_req_result(caller, monitor, tag)

      Process.exit(self(), :shutdown)
    end

    # Req and Finch raise or exit for requests they cannot make, such as
    # one with an invalid option. This is the boundary with them, so those
    # are returned as errors here rather than crashing the task with a
    # logged report. A failure in the linked Finch process ends the task,
    # which the caller sees as the task going down.
    defp request_in_worker(url_or_request) do
      url_or_request
      |> new_req_request()
      |> Req.get(into: :self)
    rescue
      exception -> {:error, exception}
    catch
      :exit, reason -> {:error, reason}
    end

    defp new_req_request(%Req.Request{} = request) do
      request
    end

    defp new_req_request(url) do
      Req.new(url: url)
    end

    # Req returns as soon as the headers arrive, and does not retry after
    # that. So the status is known before any of the body, which is relayed
    # for a 200 response and left unread for any other.
    defp relay_req_result(
           {:ok, %Req.Response{status: 200, body: %Req.Response.Async{}} = response},
           caller,
           monitor,
           tag
         ) do
      send(caller, {tag, :response, %{response | body: nil}})
      relay_req_body(response, caller, monitor, tag)
    end

    defp relay_req_result(result, caller, _monitor, tag) do
      send(caller, {tag, :done, result})
    end

    defp relay_req_body(%Req.Response{body: %{ref: ref}} = response, caller, monitor, tag) do
      receive do
        {:DOWN, ^monitor, :process, ^caller, _reason} ->
          :ok

        {^ref, _event} = message ->
          response
          |> Req.parse_message(message)
          |> relay_req_events(response, caller, monitor, tag)
      end
    end

    defp relay_req_events({:ok, events}, response, caller, monitor, tag) do
      for {:data, data} <- events do
        send(caller, {tag, :data, data})
      end

      if :done in events do
        send(caller, {tag, :done, {:ok, response}})
      else
        relay_req_body(response, caller, monitor, tag)
      end
    end

    defp relay_req_events({:error, _reason} = error, _response, caller, _monitor, tag) do
      send(caller, {tag, :done, error})
    end

    defp relay_req_events(:unknown, response, caller, monitor, tag) do
      relay_req_body(response, caller, monitor, tag)
    end

    # Waits for the response without the `:timeout`, which applies to the
    # body chunks. Until the response arrives Req may still be retrying,
    # and its own timeouts and retry limit bound the wait, so the caller
    # gets the error Req ends with rather than a time-out.
    defp await_req_response({pid, monitor, tag} = worker, timeout, open_options) do
      receive do
        {^tag, :response, response} ->
          await_req_body(worker, response, timeout, open_options)

        {^tag, :done, result} ->
          stop_req_worker(worker)
          req_result_error(result)

        {:DOWN, ^monitor, :process, ^pid, reason} ->
          flush_req_messages(tag)
          {:error, req_failed(reason)}
      end
    end

    # Waits for the first chunk before the stream is opened, so that an
    # empty body is reported as one and not as an image libvips cannot read.
    defp await_req_body(worker, response, timeout, open_options) do
      case next_req_event(worker, timeout) do
        {:data, data} ->
          open_req_stream(worker, response, data, timeout, open_options)

        :done ->
          stop_req_worker(worker)
          req_result_error({:ok, response})

        {:error, _reason} = error ->
          stop_req_worker(worker)
          error
      end
    end

    defp req_result_error({:ok, %Req.Response{status: 200} = response}) do
      message = "The image stream returned HTTP status 200 with an empty body"

      {:error,
       %Image.Error{
         message: message,
         reason: :http_error,
         value: response.status,
         operation: :from_req_stream
       }}
    end

    defp req_result_error({:ok, %Req.Response{status: status}}) do
      message = "Expected HTTP status 200 for the image stream, got #{status}"

      {:error,
       %Image.Error{
         message: message,
         reason: :http_error,
         value: status,
         operation: :from_req_stream
       }}
    end

    defp req_result_error({:error, reason}) do
      {:error, req_failed(reason)}
    end

    defp req_failed(reason) do
      exception = req_exception(reason)

      %Image.Error{
        message: req_failure_message(exception),
        reason: :request_failed,
        value: exception,
        operation: :from_req_stream
      }
    end

    # An exit reason that carries a stacktrace is turned into the exception
    # it stands for, so `:value` is an exception wherever one is known.
    defp req_exception({%{__exception__: true} = exception, _stacktrace}) do
      exception
    end

    defp req_exception({reason, [_ | _] = stacktrace}) do
      Exception.normalize(:error, reason, stacktrace)
    end

    defp req_exception(reason) do
      reason
    end

    defp req_failure_message(%{__exception__: true} = exception) do
      Exception.message(exception)
    end

    defp req_failure_message(reason) do
      "The image request failed: #{inspect(reason)}"
    end

    defp req_timed_out(timeout) do
      message = "Timed out after #{timeout}ms waiting for the image stream"
      %Image.Error{message: message, reason: :timed_out, operation: :from_req_stream}
    end

    defp open_req_stream(worker, response, first_chunk, timeout, open_options) do
      body_stream =
        Stream.resource(
          fn -> {:first, first_chunk, worker} end,
          &next_req_chunk(&1, timeout),
          &finish_req_stream/1
        )

      case open_req_body(body_stream, open_options) do
        {:ok, image} -> {:ok, image, response}
        {:error, _reason} = error -> error
      end
    catch
      {:image_req_error, error} ->
        {:error, error}
    end

    # With no options the error says why libvips could not read the image,
    # which `open/2` does not.
    defp open_req_body(body_stream, []) do
      VipsImage.new_from_enum(body_stream)
    end

    defp open_req_body(body_stream, open_options) do
      body_stream
      |> open(open_options)
      |> Image.Error.put_operation(:from_req_stream)
    end

    defp next_req_chunk({:first, data, worker}, _timeout) do
      {[data], {:streaming, worker}}
    end

    defp next_req_chunk({:streaming, worker} = state, timeout) do
      case next_req_event(worker, timeout) do
        {:data, data} -> {[data], state}
        :done -> {:halt, state}
        {:error, error} -> throw({:image_req_error, error})
      end
    end

    defp next_req_event({pid, monitor, tag}, timeout) do
      receive do
        {^tag, :data, data} ->
          {:data, data}

        {^tag, :done, {:ok, _response}} ->
          :done

        {^tag, :done, {:error, reason}} ->
          {:error, req_failed(reason)}

        {:DOWN, ^monitor, :process, ^pid, reason} ->
          {:error, req_failed(reason)}
      after
        timeout ->
          {:error, req_timed_out(timeout)}
      end
    end

    defp finish_req_stream({:first, _data, worker}) do
      stop_req_worker(worker)
    end

    defp finish_req_stream({:streaming, worker}) do
      stop_req_worker(worker)
    end

    # Stops the task if it is still running and removes its remaining
    # messages from the caller's mailbox. The task is monitored again, since
    # its first monitor may have been received, and has sent its last
    # message by the time it is reported down.
    defp stop_req_worker({pid, monitor, tag}) do
      Process.demonitor(monitor, [:flush])
      stopped = Process.monitor(pid)
      Process.exit(pid, :kill)

      receive do
        {:DOWN, ^stopped, :process, ^pid, _reason} -> flush_req_messages(tag)
      end
    end

    defp flush_req_messages(tag) do
      receive do
        {^tag, _event, _payload} -> flush_req_messages(tag)
      after
        0 -> :ok
      end
    end
  end

  @doc """
  Write an image to a file, a stream, an enumerable or
  to memory returning the image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `image_path` is the file system path to an image
    file. It may also be a stream created with
    `File.stream!/3` or with `Stream.resource/3`. Lastly,
    it can also be `:memory` in which case the image is
    written to a memory buffer.

  * `options` is a keyword list of options.
    See `Image.write/2`.

  ### Returns

  * `image` (or a binary if the destination is `:memory`), or

  * raises an exception.

  ### Example

      iex> image = Image.new!(5, 5, color: :red)
      iex> binary = Image.write!(image, :memory, suffix: ".png")
      iex> is_binary(binary)
      true

  """
  @doc subject: "Load and save"

  if match?({:module, _module}, Code.ensure_compiled(Plug)) do
    @spec write!(
            image :: Vimage.t(),
            image_path :: Path.t() | Plug.Conn.t() | Enumerable.t() | File.Stream.t() | :memory,
            options :: Options.Write.image_write_options()
          ) ::
            Vimage.t() | binary() | no_return()
  else
    @spec write!(
            image :: Vimage.t(),
            image_path :: Path.t() | Enumerable.t() | File.Stream.t() | :memory,
            options :: Options.Write.image_write_options()
          ) ::
            Vimage.t() | binary() | no_return()
  end

  def write!(%Vimage{} = image, image_path, options \\ []) do
    case write(image, image_path, options) do
      {:ok, image} -> image
      {:error, %Image.Error{} = error} -> raise error
    end
  end

  @doc """
  Encodes an image as a Windows icon (ICO) file.

  libvips has no ICO saver, so the file is assembled here: one PNG
  image per size, in the PNG-in-ICO form that every current browser
  and Windows since Vista reads. A favicon served at `/favicon.ico`
  is the usual use. `write/3` calls this function for a path ending
  in `.ico` or for `suffix: ".ico"`.

  Each size is a square. The image is fitted inside it and centred
  on a transparent background, so nothing is cropped from an image
  that is not square. An image opened with `pages: :all` contributes
  its first frame. The icon is written in sRGB with an alpha band,
  and without metadata.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:sizes` is a list of the icon sizes to include, in pixels, each
    an integer in `1..256`. The default is `[16, 32, 48]`.

  ### Returns

  * `{:ok, ico_binary}`, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, ico} = Image.to_ico(image, sizes: [16, 32])
      iex> <<0::little-16, 1::little-16, count::little-16, _rest::binary>> = ico
      iex> count
      2

      iex> Image.to_ico(Image.new!(8, 8), sizes: [512])
      {:error,
       %Image.Error{
         reason: :invalid_option,
         operation: :to_ico,
         value: {:sizes, [512]},
         message: "Invalid option :sizes: [512] must be a list of integers in 1..256"
       }}

  """
  @doc subject: "Load and save", since: "0.75.0"

  @spec to_ico(image :: Vimage.t(), options :: [{:sizes, [1..256, ...]}]) ::
          {:ok, binary()} | {:error, error()}

  def to_ico(image, options \\ []) do
    Image.Ico.encode(image, options)
  end

  @doc """
  Encodes an image as a Windows icon (ICO) file, as `to_ico/2`
  does, or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See `to_ico/2`.

  ### Returns

  * `ico_binary`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(40, 20, color: :blue)
      iex> ico = Image.to_ico!(image, sizes: [16])
      iex> binary_part(ico, 0, 6)
      <<0, 0, 1, 0, 1, 0>>

  """
  @doc subject: "Load and save", since: "0.75.0"

  @spec to_ico!(image :: Vimage.t(), options :: [{:sizes, [1..256, ...]}]) ::
          binary() | no_return()

  def to_ico!(image, options \\ []) do
    case to_ico(image, options) do
      {:ok, ico} -> ico
      {:error, %Image.Error{} = error} -> raise error
    end
  end

  @doc """
  Convert an image into an enumerable
  stream.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:suffix` is the file suffix that selects the format, such as
    `".jpg"`. It is required.

  * `:buffer_size` is the size in bytes for
    each chunk in the stream being written.
    Some services, like AWS S3, require a minimum
    5 MiB per chunk to be delivered and this option
    can be used to satisfy that requirement. The
    default is unbuffered.

  For additional options see `Image.write/3`.

  ### Returns

  * An `t:Enumerable.t/0` of binaries suitable for
    streaming to an external service such as
    S3, Minio or any other enumerable consumer, or

  * raises an `Image.Error` when an option is missing or
    invalid: reason `:missing_option` without `:suffix`,
    `:unknown_image_type` for a suffix libvips cannot write,
    and `:invalid_option` for any other bad option. See
    `stream/2` for a version that returns these as
    `{:error, reason}`. The image is encoded as the stream
    is consumed, so an error from libvips while encoding is
    raised during enumeration. A TIFF or HEIF is encoded
    first and streamed as one binary, since their savers
    cannot write to a stream, so an error is raised here.

  > #### S3 and Buffer Size {: .info}
  > You may get an error from S3 if you do not specify a buffer size.
  >
  > ```text
  > EntityTooSmall: Your proposed upload is smaller than the minimum allowed object size.
  > ```
  >
  > Since AWS S3 requires multipart uploads to be 5MiB per chunk, we specify
  > the `:buffer_size` option to `Image.stream!/2`.

  ### Example

  In this example an image is resized
  and then streamed into AWS S3:

      "some/image.jpg"
      |> Image.thumbnail!(200)
      |> Image.stream!(suffix: ".jpg", buffer_size: 5_242_880)
      |> ExAws.S3.upload("images", "some_object_name.jpg")
      |> ExAws.request()

  """
  @doc subject: "Load and save"

  @spec stream!(Vimage.t(), options :: Options.Write.image_write_options()) ::
          Enumerable.t() | no_return()
  def stream!(%Vimage{} = image, options \\ []) do
    case stream(image, options) do
      {:ok, stream} -> stream
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Convert an image into an enumerable stream, returning an error
  for invalid options instead of raising.

  This is `stream!/2` for a caller that handles errors as values.
  The image is encoded as the stream is consumed, so an error from
  libvips while encoding is still raised during enumeration. A TIFF
  or HEIF is encoded first and streamed as one binary, since their
  savers cannot write to a stream, so an error from encoding it is
  returned.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:suffix` is the file suffix that selects the format, such as
    `".jpg"`. It is required.

  * `:buffer_size` is the size in bytes for each chunk in the
    stream. The default is unbuffered.

  For additional options see `Image.write/3`.

  ### Returns

  * `{:ok, stream}` where `stream` is an `t:Enumerable.t/0` of
    binaries, or

  * `{:error, %Image.Error{reason: :missing_option}}` without
    `:suffix`, `{:error, %Image.Error{reason: :unknown_image_type}}`
    for a suffix libvips cannot write, or
    `{:error, %Image.Error{reason: :invalid_option}}` for any
    other bad option, or

  * `{:error, %Image.Error{}}` if a TIFF or HEIF cannot be encoded.

  ### Examples

      iex> image = Image.new!(4, 4, color: :blue)
      iex> {:ok, stream} = Image.stream(image, suffix: ".png")
      iex> <<137, "PNG", _rest::binary>> = Enum.into(stream, <<>>)

      iex> image = Image.new!(4, 4, color: :blue)
      iex> {:error, %Image.Error{operation: :stream}} = Image.stream(image, suffix: ".png", nope: 1)

  """
  @doc subject: "Load and save", since: "1.1.0"

  @spec stream(Vimage.t(), options :: Options.Write.image_write_options()) ::
          {:ok, Enumerable.t()} | {:error, error()}

  def stream(%Vimage{} = image, options \\ []) do
    with {:ok, image} <- convert_for_format(image, options[:suffix]) do
      stream_image(image, options)
    end
  end

  defp stream_image(image, options) do
    case Options.Write.validate_options(image, options, :require_suffix) do
      {:ok, options} ->
        {suffix, options} = Keyword.pop(options, :suffix)
        {buffer_size, options} = Keyword.pop(options, :buffer_size, :unbuffered)

        with {:ok, stream} <- encoded_chunks(image, suffix, options) do
          {:ok, buffered(stream, buffer_size)}
        end

      {:error, _reason} = error ->
        Image.Error.put_operation(error, :stream)
    end
  end

  defp buffered(stream, buffer_size) when buffer_size in [:unbuffered, 0] do
    stream
  end

  defp buffered(stream, buffer_size) do
    buffer!(stream, buffer_size)
  end

  # The encoded image as an enumerable of binaries. A format whose saver
  # seeks is encoded now, so an error from libvips is returned here rather
  # than raised while the stream is read.
  defp encoded_chunks(image, suffix, options) do
    format = suffix <> loader_options(options)

    if String.downcase(suffix) in @seeking_suffixes do
      case VipsImage.write_to_buffer(image, format) do
        {:ok, binary} -> {:ok, [binary]}
        {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :write)}
      end
    else
      {:ok, Vimage.write_to_stream(image, format)}
    end
  end

  # Rebuffers a stream into chunks of a minimum size.
  # This is useful when streaming to AWS S3 which requires
  # a minimum 5 MiB chunk size for multi-part uploads.

  defp buffer!(stream, buffer_size) do
    Stream.transform(
      stream,
      fn -> <<>> end,
      fn bin, acc ->
        rebuffer(acc <> bin, buffer_size, [])
      end,
      fn
        <<>> -> {[], <<>>}
        rest -> {[rest], <<>>}
      end,
      fn _acc -> :ok end
    )
  end

  # Splits the accumulated binary into as many buffer_size chunks as
  # are available, carrying the remainder. A single incoming chunk
  # from libvips can be much larger than buffer_size so more than one
  # chunk may be emitted per element.
  defp rebuffer(data, buffer_size, chunks) when byte_size(data) >= buffer_size do
    <<chunk::binary-size(^buffer_size), rest::binary>> = data
    rebuffer(rest, buffer_size, [chunk | chunks])
  end

  defp rebuffer(rest, _buffer_size, chunks) do
    {Enum.reverse(chunks), rest}
  end

  @doc """
  Scans the `condition_image` cond and uses it to select
  pixels from either the `if_image` or the `else_image`.

  Non-zero means copy a pixel from `if_image`, `0` means
  copy a pixel from `else_image`.

  ### Arguments

  * `condition_image` is any image. Typically it is an image
    formed by the relation operations such as `Image.Math.greater_than/2`.

  * `if_image_or_color` is either an `t:Vix.Vips.Image.t/0` or
    a `t:Image.Pixel.t/0`. If a color is provided then
    an image the size of `condition_image` is constructed and
    filled with the color, encoded as described in the notes.

  * `else_image_or_color` is either an `t:Vix.Vips.Image.t/0` or
    a `t:Image.Pixel.t/0`, treated in the same way as
    `if_image_or_color`.

  * `options` is a keyword list of options.

  ### Options

  * `:blend` is a boolean indicating if a the operation should blend
    smoothly between `then` and `else` images. The default is `false`.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Notes

  A color given with an image for the other branch is encoded for
  that image's interpretation and bands. When both branches are
  colors, they are encoded for `condition_image`, except when it
  has one or two bands (a mask) and either color is more than a
  number: then the colors are resolved in sRGB, with an alpha band
  if either has one, so `Image.if_then_else(mask, :green, :white)`
  is green and white. Numbers, as in `Image.if_then_else(mask, 255, 0)`,
  are always encoded for `condition_image`.

  Any image can have either 1 band or `n` bands, where `n`
  is the same for all the non-1-band images. Single band
  images are then effectively copied to make n-band images.

  When both are images of more than one band, `else_image` is
  converted to the ICC profile of `if_image`, so it keeps its
  colors. See `Image.ICCProfile.match/3`.

  Images `if_image` and `else_image` are cast up to the
  smallest common format. The `condition_image` is cast to
  `{:u, 8}`.

  If the images differ in size, the smaller images are
  enlarged to match the largest by adding zero pixels along
  the bottom and right.

  The gain map of an UltraHDR image is chosen by the condition as
  well, so it shows nothing of what is not chosen, and a color gets
  no HDR boost. It is removed when that cannot be done: when the
  images differ in size, the condition has more than one band or is
  made from an image that can be read only once, or the two images
  have gain maps that do not match. See the
  [HDR and gain maps](hdr_and_gain_maps.md) guide.

  The output image is calculated pixel by pixel as:

      (condition_image / 255) * if_image + (1 - condition_image / 255) * else_image

  ### Example

      iex> red = Image.new!(2, 2, color: [255, 0, 0])
      iex> blue = Image.new!(2, 2, color: [0, 0, 255])
      iex> condition = Image.new!(2, 2, color: 255, bands: 1)
      iex> {:ok, image} = Image.if_then_else(condition, red, blue)
      iex> Image.get_pixel(image, 0, 0)
      {:ok, [255, 0, 0]}

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec if_then_else(
          condition_image :: Vimage.t(),
          if_image :: image_or_color(),
          else_image :: image_or_color(),
          options :: Keyword.t()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def if_then_else(condition_image, if_image_or_color, else_image_or_color, options \\ [])

  def if_then_else(
        %Vimage{} = condition_image,
        %Vimage{} = if_image,
        %Vimage{} = else_image,
        options
      ) do
    with {:ok, [if_image, else_image]} <- match_branches(if_image, else_image) do
      choose(condition_image, if_image, else_image, options)
    end
  end

  # Two colours and a mask (a condition of one or two bands): a color
  # that is not a number is resolved in sRGB, as `new/2` did before
  # colors were encoded for an image's interpretation, so `:green`
  # stays green rather than becoming the grey of a one-band mask.
  # Numbers, as in `if_then_else(mask, 255, 0)`, are still encoded
  # for the condition image.
  def if_then_else(%Vimage{} = condition_image, if_color, else_color, options)
      when is_pixel(if_color) and is_pixel(else_color) do
    {width, height, _bands} = shape(condition_image)

    with {:ok, target} <- color_target(condition_image, [if_color, else_color]),
         {:ok, if_pixel} <-
           Image.Error.put_operation(Pixel.to_pixel(target, if_color), :if_then_else),
         {:ok, else_pixel} <-
           Image.Error.put_operation(Pixel.to_pixel(target, else_color), :if_then_else),
         {:ok, if_image} <- color_image(target, if_pixel, width, height),
         {:ok, else_image} <- color_image(target, else_pixel, width, height) do
      choose(condition_image, if_image, else_image, options)
    end
  end

  def if_then_else(%Vimage{} = condition_image, if_color, else_image_or_color, options)
      when is_pixel(if_color) do
    # Encode the colour against the other branch if it is an image
    # (so that the synthesised if_image has the right shape and
    # interpretation); otherwise fall back to the condition image.
    target =
      case else_image_or_color do
        %Vimage{} = vimage -> vimage
        _ -> condition_image
      end

    with {:ok, if_color} <-
           Image.Error.put_operation(Pixel.to_pixel(target, if_color), :if_then_else),
         {:ok, if_image} <- color_image(target, if_color, width(target), height(target)) do
      if_then_else(condition_image, if_image, else_image_or_color, options)
    end
  end

  def if_then_else(%Vimage{} = condition_image, if_image_or_color, else_color, options)
      when is_pixel(else_color) do
    target =
      case if_image_or_color do
        %Vimage{} = vimage -> vimage
        _ -> condition_image
      end

    with {:ok, else_color} <-
           Image.Error.put_operation(Pixel.to_pixel(target, else_color), :if_then_else),
         {:ok, else_image} <- color_image(target, else_color, width(target), height(target)) do
      if_then_else(condition_image, if_image_or_color, else_image, options)
    end
  end

  def if_then_else(condition_image, if_image_or_color, else_image_or_color, _options) do
    {:error, invalid_branch(condition_image, if_image_or_color, else_image_or_color)}
  end

  # An image of one band is a mask or an amount as often as it is a picture,
  # so its values are used as they are.
  defp match_branches(if_image, else_image) do
    if Vimage.bands(if_image) > 1 and Vimage.bands(else_image) > 1 do
      ICCProfile.match_all([if_image, else_image])
    else
      {:ok, [if_image, else_image]}
    end
  end

  defp choose(condition_image, if_image, else_image, options) do
    blend = Keyword.get(options, :blend, false)

    condition_image
    |> Operation.ifthenelse(if_image, else_image, blend: blend)
    |> GainMap.choose(condition_image, if_image, else_image, blend)
    |> EmbeddedPreview.drop()
  end

  # An image of one color in the colorspace and band format of `target`, for
  # which `pixel` is already encoded, so it has the ICC profile of `target`
  # too. `new/3` would make it 8-bit sRGB.
  defp color_image(target, pixel, width, height) do
    with {:ok, black} <- Operation.black(1, 1, bands: length(pixel)),
         {:ok, color} <- Image.Math.add(black, pixel),
         {:ok, color} <- Operation.cast(color, Vimage.format(target)),
         {:ok, color} <- ICCProfile.copy(color, target),
         {:ok, image} <- Operation.embed(color, 0, 0, width, height, extend: :VIPS_EXTEND_COPY) do
      Operation.copy(image,
        interpretation: Vimage.interpretation(target),
        xres: Vimage.xres(target),
        yres: Vimage.yres(target)
      )
    end
  end

  # The argument `if_then_else/4` cannot use: a condition that is not an
  # image, or a branch that is neither an image nor a color.
  defp invalid_branch(%Vimage{}, %Vimage{}, else_image_or_color) do
    invalid_if_then_else_argument(:else_image_or_color, else_image_or_color)
  end

  defp invalid_branch(%Vimage{}, if_image_or_color, _else_image_or_color) do
    invalid_if_then_else_argument(:if_image_or_color, if_image_or_color)
  end

  defp invalid_branch(condition_image, _if_image_or_color, _else_image_or_color) do
    invalid_if_then_else_argument(:condition_image, condition_image)
  end

  defp invalid_if_then_else_argument(:condition_image, value) do
    %Image.Error{
      reason: :invalid_argument,
      operation: :if_then_else,
      value: value,
      message: "Invalid condition image #{inspect(value, limit: 4)}. Must be an image"
    }
  end

  defp invalid_if_then_else_argument(name, value) do
    %Image.Error{
      reason: :invalid_argument,
      operation: :if_then_else,
      value: value,
      message: "Invalid #{name} #{inspect(value, limit: 4)}. Must be an image or a color"
    }
  end

  # The image whose interpretation and bands the two colors of
  # `if_then_else/4` are encoded for: the condition image, unless it is
  # a mask and a color is more than a number, when it is a 1x1 sRGB
  # image with an alpha band if either color has one.
  defp color_target(condition_image, colors) do
    if bands(condition_image) >= 3 or Enum.all?(colors, &numeric_color?/1) do
      {:ok, condition_image}
    else
      srgb_color_target(colors)
    end
  end

  defp srgb_color_target(colors) do
    with {:ok, alpha?} <- any_color_alpha?(colors) do
      bands =
        if alpha? do
          4
        else
          3
        end

      new(1, 1, bands: bands)
    end
  end

  defp any_color_alpha?(colors) do
    Enum.reduce_while(colors, {:ok, false}, &color_alpha?/2)
  end

  defp color_alpha?(color, {:ok, alpha?}) do
    if numeric_color?(color) do
      {:cont, {:ok, alpha?}}
    else
      srgb_alpha(Pixel.to_srgb(color), alpha?)
    end
  end

  defp srgb_alpha({:ok, [_r, _g, _b, _alpha]}, _alpha?) do
    {:cont, {:ok, true}}
  end

  defp srgb_alpha({:ok, _pixel}, alpha?) do
    {:cont, {:ok, alpha?}}
  end

  defp srgb_alpha({:error, _reason} = error, _alpha?) do
    {:halt, error}
  end

  defp numeric_color?(color) when is_number(color) do
    true
  end

  defp numeric_color?(color) when is_list(color) do
    Enum.all?(color, &is_number/1)
  end

  defp numeric_color?(_color) do
    false
  end

  @doc """
  Scans the condition image cond and uses it to select
  pixels from either the `if_image` or the `else_image`.
  Raise an exception on error.

  Non-zero means copy a pixel from `if_image`, `0` means
  copy a pixel from `else_image`.

  ### Arguments

  * `condition_image` is any image. Typically it is an image
    formed by the relation operations such as `Image.Math.greater_than/2`.

  * `if_image_or_color` is either an `t:Vix.Vips.Image.t/0` or
    a `t:Image.Pixel.t/0`. A color is encoded as described in
    `if_then_else/4`.

  * `else_image_or_color` is either an `t:Vix.Vips.Image.t/0` or
    a `t:Image.Pixel.t/0`, treated in the same way as
    `if_image_or_color`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Notes

  Any image can have either 1 band or `n` bands, where `n`
  is the same for all the non-1-band images. Single band
  images are then effectively copied to make n-band images.

  When both are images of more than one band, `else_image` is
  converted to the ICC profile of `if_image`, so it keeps its
  colors. See `Image.ICCProfile.match/3`.

  Images `if_image` and `else_image` are cast up to the
  smallest common format. The `condition_image` is cast to
  `{:u, 8}`.

  If the images differ in size, the smaller images are
  enlarged to match the largest by adding zero pixels along
  the bottom and right.

  The output image is calculated pixel by pixel as:

      (condition_image / 255) * if_image + (1 - condition_image / 255) *`else_image`

  ### Example

      iex> red = Image.new!(2, 2, color: [255, 0, 0])
      iex> blue = Image.new!(2, 2, color: [0, 0, 255])
      iex> condition = Image.new!(2, 2, color: 0, bands: 1)
      iex> image = Image.if_then_else!(condition, red, blue)
      iex> Image.get_pixel!(image, 0, 0)
      [0, 0, 255]

  """
  @doc subject: "Operation", since: "0.30.0"

  @spec if_then_else!(
          condition_image :: Vimage.t(),
          if_image :: image_or_color(),
          else_image :: image_or_color(),
          options :: Keyword.t()
        ) ::
          Vimage.t() | no_return()

  def if_then_else!(%Vimage{} = condition_image, if_color, else_image_or_color, options \\ []) do
    case if_then_else(condition_image, if_color, else_image_or_color, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Automatically determine the chroma key
  color of an image.

  The top left 10x10 pixels of the flattened
  image are averaged to produce a color sample
  that can then be used by `Image.chroma_mask/2`,
  `Image.chroma_key/2` and `Image.trim/2`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, color}` where `color` is an RGB color as a
    three-element list of integers, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(50, 50, color: [0, 255, 0])
      iex> Image.chroma_color(image)
      {:ok, [0, 255, 0]}

  """

  # Original python code
  #   this will be an RGB triple eg. [10, 10, 240]
  #   key_colour = [i.avg() for i in foreground.crop(0, 0, 10, 10).bandsplit()]

  @doc subject: "Operation", since: "0.13.0"

  @spec chroma_color(image :: Vimage.t()) :: {:ok, [number()]} | {:error, error()}
  def chroma_color(%Vimage{} = image) do
    with {:ok, flattened} <- flatten(image),
         {:ok, cropped} <- Image.crop(flattened, 0, 0, 10, 10) do
      average(cropped)
    end
  end

  @doc """
  Automatically determine the chroma key
  color of an image or raise an exception.

  The top left 10x10 pixels of the flattened
  image are averaged to produce a color sample
  that can then be used by `Image.chroma_mask/2`,
  `Image.chroma_key/2` and `Image.trim/2`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * An RGB color as a three-element list of integers.

  ### Example

      iex> image = Image.new!(50, 50, color: [0, 255, 0])
      iex> Image.chroma_color!(image)
      [0, 255, 0]

  """
  @doc subject: "Operation", since: "0.73.0"

  @spec chroma_color!(image :: Vimage.t()) :: [number()] | no_return()
  def chroma_color!(%Vimage{} = image) do
    case chroma_color(image) do
      {:ok, color} -> color
      {:error, reason} -> raise Image.Error, reason
    end
  end

  defp max_band_index(image) do
    Image.bands(image) - 1
  end

  defp band_range(image) do
    0..max_band_index(image)
  end

  @doc """
  Return a chroma-based masked image.

  Chroma masking is the process of removing a background color
  from an image and returning the remaining content as an alpha
  mask.

  Colors are compared band by band in the image's own colorspace.
  To match colors as the eye does, call it on an image converted
  to `:lab`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  There are two masking strategies available: the
  thresholding strategy (default) and the color
  range strategy. They are mutually exclusive:
  combining options from both strategies, or
  supplying only one of `:greater_than` and
  `:less_than`, returns an error.

  #### Threshold strategy

  Masks colors within a threshold of a single color.

  * `:color` is an RGB color which represents the
    chroma key to be masked. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:auto` in which the average of the top left `10x10`
    pixels of the image is used.

  * `:threshold` is a positive integer to indicate the
    threshold around `:color` when calculating the mask,
    in 8-bit levels whatever the format of the image. The
    default is `20`.

  #### Color range strategy

  Masks colors falling between two bounds. Both options
  are required.

  * `:greater_than` is an RGB color which represents the lower
     end of the color range to be masked. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  * `:less_than` is an RGB color which represents the upper
     end of the color range to be masked. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  ### Returns

  * `{:ok, mask_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 20, color: [0, 255, 0])
      iex> {:ok, mask} = Image.chroma_mask(image, color: [0, 255, 0])
      iex> Image.shape(mask)
      {20, 20, 1}

  """

  # Original python code for thresholding from: https://github.com/libvips/libvips/discussions/3097#discussioncomment-3892994
  #    threshold = 20
  #    mask = ((foreground - key_colour) ** 2).bandmean() > (3 * threshold ** 2)

  @doc subject: "Mask", since: "0.13.0"

  @spec chroma_mask(image :: Vimage.t(), options :: ChromaKey.chroma_key_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def chroma_mask(%Vimage{} = image, options \\ []) do
    validated = Options.ChromaKey.validate_options(image, options)

    with {:ok, options} <- Image.Error.put_operation(validated, :chroma_mask) do
      do_chroma_mask(image, options)
    end
  end

  defp do_chroma_mask(%Vimage{} = image, %{strategy: :threshold, color: color, threshold: threshold}) do
    alias Image.Math

    # The mask is computed from the color bands only so any alpha
    # band is split off and the color is truncated to match.
    {color_image, _alpha} = split_alpha(image)

    with {:ok, color} <- maybe_calculate_color(image, color),
         color = Pixel.strip_alpha(color, image),
         {:ok, {color_image, color}} <- to_8_bit_levels(color_image, color),
         {:ok, difference} <- Math.subtract(color_image, color),
         {:ok, squared} <- Math.pow(difference, 2),
         {:ok, mean} <- Operation.bandmean(squared) do
      Math.greater_than(mean, 3 * threshold ** 2)
    end
  end

  defp do_chroma_mask(%Vimage{} = image, %{
         strategy: :range,
         greater_than: greater_than,
         less_than: less_than
       }) do
    alias Image.Math

    with {:ok, greater} <- Math.greater_than(image, greater_than),
         {:ok, less} <- Math.less_than(image, less_than),
         {:ok, color_mask} <- Math.boolean_and(greater, less),
         {:ok, mask} <- Operation.bandbool(color_mask, :VIPS_OPERATION_BOOLEAN_AND) do
      Operation.invert(mask)
    end
  end

  # The thresholds of `chroma_mask/2` and `trim/2` count 8-bit levels, which
  # 16-bit and linear values are not, so such an image (without alpha) is
  # compared as its 8-bit counterpart. `color` is encoded for the image.
  defp to_8_bit_levels(image, color) do
    case interpretation_8_bit(Vimage.interpretation(image)) do
      {:ok, interpretation} ->
        with {:ok, pixel} <- color_image(image, color, 1, 1),
             {:ok, pixel} <- Operation.colourspace(pixel, interpretation),
             {:ok, color} <- get_pixel(pixel, 0, 0),
             {:ok, image} <- Operation.colourspace(image, interpretation) do
          {:ok, {image, color}}
        end

      :error ->
        {:ok, {image, color}}
    end
  end

  # The alpha band of `image`, scaled to 0..255.
  defp alpha_to_8_bit_levels(alpha, image) do
    case Pixel.alpha_for(image, :opaque) do
      {:ok, opaque} when opaque != 255 -> Operation.linear(alpha, [255 / opaque], [0.0])
      _other -> {:ok, alpha}
    end
  end

  defp interpretation_8_bit(:VIPS_INTERPRETATION_GREY16) do
    {:ok, :VIPS_INTERPRETATION_B_W}
  end

  defp interpretation_8_bit(interpretation)
       when interpretation in [:VIPS_INTERPRETATION_RGB16, :VIPS_INTERPRETATION_scRGB] do
    {:ok, :VIPS_INTERPRETATION_sRGB}
  end

  defp interpretation_8_bit(_interpretation) do
    :error
  end

  defp maybe_calculate_color(image, :auto) do
    chroma_color(image)
  end

  defp maybe_calculate_color(_image, color) do
    {:ok, color}
  end

  @doc """
  Return a chroma-based masked image or raises
  an exception.

  Chroma masking is the process of removing a background color
  from an image and returning the remaining content as an alpha
  mask.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  There are two masking strategies available: the
  thresholding strategy (default) and the color
  range strategy. They are mutually exclusive:
  combining options from both strategies, or
  supplying only one of `:greater_than` and
  `:less_than`, returns an error.

  #### Threshold strategy

  Masks colors within a threshold of a single color.

  * `:color` is an RGB color which represents the
    chroma key to be masked. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:auto` in which the average of the top left `10x10`
    pixels of the image is used.

  * `:threshold` is a positive integer to indicate the
    threshold around `:color` when calculating the mask,
    in 8-bit levels whatever the format of the image. The
    default is `20`.

  #### Color range strategy

  Masks colors falling between two bounds. Both options
  are required.

  * `:greater_than` is an RGB color which represents the lower
    end of the color range to be masked. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name.

  * `:less_than` is an RGB color which represents the upper
    end of the color range to be masked. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name.

  ### Returns

  * `mask_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 20, color: [0, 255, 0])
      iex> mask = Image.chroma_mask!(image, color: [0, 255, 0])
      iex> Image.shape(mask)
      {20, 20, 1}

  """
  @doc subject: "Mask", since: "0.13.0"

  @spec chroma_mask!(image :: Vimage.t(), options :: ChromaKey.chroma_key_options()) ::
          Vimage.t() | no_return()

  def chroma_mask!(%Vimage{} = image, options \\ []) do
    case chroma_mask(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Chroma key an image.

  Chroma keying is the process of removing a background color
  from an image resulting in a foreground image that may
  be composited over another image.

  If the image already has an alpha band then the
  image is flattened before adding the image mask
  as a new alpha band.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  There are two masking strategies available: the
  thresholding strategy (default) and the color
  range strategy. They are mutually exclusive:
  combining options from both strategies, or
  supplying only one of `:greater_than` and
  `:less_than`, returns an error.

  #### Threshold strategy

  Masks colors within a threshold of a single color.

  * `:color` is an RGB color which represents the
    chroma key to be masked. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:auto` in which the average of the top left `10x10`
    pixels of the image is used.

  * `:threshold` is a positive integer to indicate the
    threshold around `:color` when calculating the mask,
    in 8-bit levels whatever the format of the image. The
    default is `20`.

  #### Color range strategy

  Masks colors falling between two bounds. Both options
  are required.

  * `:greater_than` is an RGB color which represents the lower
     end of the color range to be masked. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  *  `:less_than` is an RGB color which represents the upper
     end of the color range to be masked. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  ### Returns

  * `{:ok, masked_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 20, color: [0, 255, 0])
      iex> {:ok, keyed} = Image.chroma_key(image, color: [0, 255, 0])
      iex> Image.shape(keyed)
      {20, 20, 4}
      iex> Image.get_pixel(keyed, 10, 10)
      {:ok, [0, 255, 0, 0]}

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec chroma_key(image :: Vimage.t(), options :: ChromaKey.chroma_key_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def chroma_key(%Vimage{} = image, options \\ []) do
    with {:ok, options} <- Options.ChromaKey.validate_options(image, options),
         {:ok, mask} <- do_chroma_mask(image, options),
         {:ok, flattened} <- flatten(image),
         {:ok, alpha} <- mask_to_alpha(mask, flattened) do
      Operation.bandjoin([flattened, alpha])
    end
  end

  @doc """
  Chroma key an image and return an image or
  raise an exception.

  Chroma keying is the process of removing a background color
  from an image resulting in a foreground image that may
  be composited over another image.

  If the image already has an alpha band then the
  image is flattened before adding the image mask
  as a new alpha band.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  There are two masking strategies available: the
  thresholding strategy (default) and the color
  range strategy. They are mutually exclusive:
  combining options from both strategies, or
  supplying only one of `:greater_than` and
  `:less_than`, returns an error.

  #### Threshold strategy

  Masks colors within a threshold of a single color.

  * `:color` is an RGB color which represents the
    chroma key to be masked. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:auto` in which the average of the top left `10x10`
    pixels of the image is used.

  * `:threshold` is a positive integer to indicate the
    threshold around `:color` when calculating the mask,
    in 8-bit levels whatever the format of the image. The
    default is `20`.

  #### Color range strategy

  Masks colors falling between two bounds. Both options
  are required.

  * `:greater_than` is an RGB color which represents the lower
     end of the color range to be masked. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  *  `:less_than` is an RGB color which represents the upper
     end of the color range to be masked. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  ### Returns

  * `masked_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 20, color: [0, 255, 0])
      iex> keyed = Image.chroma_key!(image, color: [0, 255, 0])
      iex> Image.has_alpha?(keyed)
      true

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec chroma_key!(image :: Vimage.t(), options :: ChromaKey.chroma_key_options()) ::
          Vimage.t() | no_return()

  def chroma_key!(%Vimage{} = image, options \\ []) do
    case chroma_key(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Applies a gaussian blur to an image.

  In an image with an alpha band, each pixel's color counts in
  proportion to its opacity, so the color hidden by a transparent
  pixel does not show at the blurred edge.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:sigma` is the `float` size of the mask
    to use. A larger number makes the image more
    blurry. A range between `1.0` and `10.0`
    is normally appropriate. The default is
    `#{@default_blur_sigma}`.

  * `:min_amplitude` is a `float` that determines
    the accuracy of the mask. The default is `0.2`.
    A smaller number will generate a larger, more
    accurate mask.

  * `:precision` is `:integer` or `:float`. `:integer`
    rounds the mask to whole numbers, which is faster but
    coarse for a `:sigma` below about `3.0`. `:float` does
    not. For a true gaussian use `:float` with a
    `:min_amplitude` of `0.01`. With `:float`, `:sigma` is at
    most `1000`, and one of `8` or more with a `:min_amplitude`
    up to `0.05` is computed on a reduced image, which is much
    faster and within about one level in 255. The default is
    `:integer`.

  ### Notes

  * The result for an image with an alpha band is computed into
    memory, because many such effects in a row would otherwise stop
    the VM. One that can be read only once, such as a `thumbnail/3`
    of a path, is not computed. See the
    [Performance](performance.md#pipeline-depth) guide.

  ### Returns

  * `{:ok, blurred_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 20, color: :cyan)
      iex> {:ok, blurred} = Image.blur(image, sigma: 2.0)
      iex> Image.shape(blurred)
      {20, 20, 3}

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec blur(image :: Vimage.t(), options :: Options.Blur.blur_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def blur(%Vimage{} = image, options \\ []) do
    with {:ok, options} <- Options.Blur.validate_options(options) do
      blurred =
        if has_alpha?(image) do
          blur_by_opacity(image, options)
        else
          do_blur(image, options)
        end

      filtered(blurred, image, fn gain_map, scale ->
        do_blur(gain_map, %{options | sigma: options.sigma * scale})
      end)
    end
  end

  # Finishes a filter that takes detail out of an image. The gain map still has
  # that detail, so it is filtered in the same way, by `filter`, which receives
  # it and its scale. The previews of the image are dropped.
  defp filtered(result, image, filter) do
    result
    |> GainMap.carry(image, fn gain_map, {x_scale, y_scale} ->
      filter.(gain_map, max(x_scale, y_scale))
    end)
    |> EmbeddedPreview.drop()
  end

  # Finishes an operation that covers part of an image, which its gain map and
  # its previews would still show.
  defp covered(result) do
    result
    |> GainMap.drop()
    |> EmbeddedPreview.drop()
  end

  # Finishes an operation that hides the transparent parts of an image.
  defp without_transparent(result, image) do
    result
    |> GainMap.flatten(image)
    |> EmbeddedPreview.drop()
  end

  # The gain map of a flattened image is made from the alpha band of the image,
  # which is then read twice.
  defp readable_twice(image) do
    if GainMap.gain_map?(image) do
      repeatable(image)
    else
      {:ok, image}
    end
  end

  # Colour counts in proportion to its opacity, so the color that a
  # transparent pixel hides does not spread into the pixels around it.
  defp blur_by_opacity(%Vimage{} = image, options) do
    format = Vimage.format(image)

    with {:ok, premultiplied} <- Operation.premultiply(image),
         {:ok, premultiplied} <- blurred_format(premultiplied, format, options),
         {:ok, blurred} <- do_blur(premultiplied, options),
         {:ok, unpremultiplied} <- Operation.unpremultiply(blurred),
         {:ok, rounded} <- round_to_format(unpremultiplied, format) do
      compute_if_repeatable(rounded)
    end
  end

  # Weighing by opacity takes so many libvips operations that a few effects in
  # a row exhaust the stack of the thread that frees them, which stops the VM.
  # Computing the result here ends the chain. An image that can be read only
  # once is left alone, or the caller could not use it again.
  defp compute_if_repeatable(image) do
    if read_once?(image) do
      {:ok, image}
    else
      copy_memory(image)
    end
  end

  # An image that can be read more than once.
  defp repeatable(image) do
    if read_once?(image) do
      copy_memory(image)
    else
      {:ok, image}
    end
  end

  # libvips marks an image opened for sequential access, as `thumbnail/3` opens
  # a path, and everything made from it.
  defp read_once?(image) do
    match?({:ok, 1}, VipsImage.header_value(image, "vips-sequential"))
  end

  # Premultiplying gives a float image. libvips blurs one with an integer
  # mask about 20 times slower than 8-bit values, for a difference of two
  # levels at most in what is seen, so only `:float` blurs it as it is.
  defp blurred_format(premultiplied, format, %{precision: :integer}) do
    round_to_format(premultiplied, format)
  end

  defp blurred_format(premultiplied, _format, %{precision: :float}) do
    {:ok, premultiplied}
  end

  # Takes validated options so `feather/2` can blur without validating twice.
  defp do_blur(%Vimage{} = image, %{precision: :integer} = options) do
    Operation.gaussblur(image, options.sigma, "min-ampl": options.min_amplitude)
  end

  defp do_blur(%Vimage{} = image, %{precision: :float} = options) do
    with {:ok, blurred} <- float_blur(image, options, reduction(options)) do
      round_to_format(blurred, Vimage.format(image))
    end
  end

  # A coarse mask is cut off where the blur is still strong, which does not
  # scale down to whole pixels, so it is applied at full size.
  defp reduction(%{sigma: sigma, min_amplitude: min_amplitude})
       when min_amplitude <= @reduced_blur_min_amplitude do
    floor(sigma / @reduced_blur_sigma)
  end

  defp reduction(_options) do
    1
  end

  defp float_blur(image, options, factor) when factor < 2 do
    blur_options = ["min-ampl": options.min_amplitude, precision: :VIPS_PRECISION_FLOAT]
    Operation.gaussblur(image, options.sigma, blur_options)
  end

  # The cost of a float mask grows with `:sigma`, so a strong blur is
  # computed on an image reduced by `factor`, which loses nothing that the
  # blur would leave, and enlarged again.
  defp float_blur(image, %{sigma: sigma} = options, factor) do
    # Averaging squares blurs a little by itself, with this variance.
    variance = (factor * factor - 1) / 12
    options = %{options | sigma: :math.sqrt(sigma * sigma - variance) / factor}

    on_reduced(image, factor, &float_blur(&1, options, 1))
  end

  # Applies a mask, with `fun`, to the image reduced by `factor`, and enlarges
  # the result. The edges are first extended by three reduced pixels or more, so
  # that every reduced pixel is the average of a whole square and the outermost
  # are the edge itself, which the mask repeats as far as it reaches.
  defp on_reduced(image, factor, fun) do
    margin = 3 * factor
    width = next_multiple(width(image), factor) + 2 * margin
    height = next_multiple(height(image), factor) + 2 * margin
    extend = [extend: :VIPS_EXTEND_COPY]

    with {:ok, extended} <- Operation.embed(image, margin, margin, width, height, extend),
         {:ok, extended} <- Operation.cast(extended, float_format(Vimage.format(image))),
         {:ok, reduced} <- Operation.shrink(extended, factor, factor),
         {:ok, blurred} <- fun.(reduced) do
      enlarge(blurred, factor, [margin, margin, width(image), height(image)])
    end
  end

  # `Operation.resize/3` moves the image it enlarges by half a pixel, so
  # the enlargement is an affine transform that puts centre on centre.
  defp enlarge(image, factor, area) do
    offset = (factor - 1) / 2

    with {:ok, bicubic} <- Interpolate.new("bicubic") do
      Operation.affine(image, [factor / 1, 0.0, 0.0, factor / 1],
        interpolate: bicubic,
        odx: offset,
        ody: offset,
        oarea: area,
        extend: :VIPS_EXTEND_COPY
      )
    end
  end

  defp next_multiple(size, factor) do
    factor * ceil(size / factor)
  end

  defp float_format(:VIPS_FORMAT_DOUBLE) do
    :VIPS_FORMAT_DOUBLE
  end

  defp float_format(_format) do
    :VIPS_FORMAT_FLOAT
  end

  # A float mask gives a float image. libvips truncates when it casts one
  # to an integer format, so it is rounded first.
  defp round_to_format(%Vimage{} = image, format)
       when format in [:VIPS_FORMAT_FLOAT, :VIPS_FORMAT_DOUBLE] do
    Operation.cast(image, format)
  end

  defp round_to_format(%Vimage{} = image, format) do
    with {:ok, rounded} <- Operation.round(image, :VIPS_OPERATION_ROUND_RINT) do
      Operation.cast(rounded, format)
    end
  end

  @doc """
  Applies a gaussian blur to an image.

  In an image with an alpha band, each pixel's color counts in
  proportion to its opacity, so the color hidden by a transparent
  pixel does not show at the blurred edge.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:sigma` is the `float` size of the mask
    to use. A larger number makes the image more
    blurry. A range between `1.0` and `10.0`
    is normally appropriate. The default is
    `#{@default_blur_sigma}`.

  * `:min_amplitude` is a `float` that determines
    the accuracy of the mask. The default is `0.2`.
    A smaller number will generate a larger, more
    accurate mask.

  * `:precision` is `:integer` or `:float`. `:integer`
    rounds the mask to whole numbers, which is faster but
    coarse for a `:sigma` below about `3.0`. `:float` does
    not. For a true gaussian use `:float` with a
    `:min_amplitude` of `0.01`. With `:float`, `:sigma` is at
    most `1000`, and one of `8` or more with a `:min_amplitude`
    up to `0.05` is computed on a reduced image, which is much
    faster and within about one level in 255. The default is
    `:integer`.

  ### Returns

  * `blurred_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 20, color: :cyan)
      iex> blurred = Image.blur!(image, sigma: 2.0)
      iex> Image.shape(blurred)
      {20, 20, 3}

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec blur!(image :: Vimage.t(), options :: Options.Blur.blur_options()) ::
          Vimage.t() | no_return()

  def blur!(%Vimage{} = image, options \\ []) do
    case blur(image, options) do
      {:ok, blurred_image} -> blurred_image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Sharpens an image.

  Selectively sharpens the `L` channel of a LAB image. `image`
  is converted to `:labs` for sharpening and then converted back
  to its original interpretation.

  In an image with an alpha band, each pixel's color counts in
  proportion to its opacity, so the color hidden by a transparent
  pixel does not show at an edge. The alpha band is left as it is.

  The operation performs a gaussian blur and subtracts from `image` to generate a
  high-frequency signal. This signal is passed through a lookup table formed
  from the five parameters and then added back to `image`.

  The lookup table is formed like this:

  ```
                      ^
                   y2 |          -----------
                      |         /
                      |        / slope m2
                      |    .../
              -x1     | ...   |
  -------------------...---------------------->
              |   ... |      x1
              |... slope m1
              /       |
             / m2     |
            /         |
           /          |
          /           |
         /            |
  ______/             | -y3
                      |
  ```

  Where:

  * `m1` is `:flat_amount`.

  * `m2` is `:jagged_amount`.

  * `x1` is `:threshold`.

  * `y2` is `:max_brightening`.

  * `y3` is `:max_darkening`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:jagged_amount` is the primary means of specifing how much
    sharpening to apply. Shaprening is applied to the jagged areas
    of the image. It is a float greater or equal to `0.0`
    with a default of `3.0`.

  * `:flat_amount` is the specifies how much
    sharpening to apply to flat areas of the image. It is a float
    greater or equal to `0.0` with a default of `0.0`.

  * `:threshold` indicates where the transition from the flat
    part of the image to the jaggy part of the image is to be
    considered on the curve. It is a float amount greater than
    or equal to `0.0` with a default of `2.0`.

  * `:max_brightening` specifies how much the image may be
    brightened as part of the sharpening process. It is a positive
    integer greater than or equal to `0`. The default is `10`.

  * `:max_darkening` specifies how much the image may be
    darkened as part of the sharpening process. It is a positive
    integer greater than or equal to `0`. The default is `20`.

  * `:sigma` changes the width of the sharpening fringe and can be
    adjusted according to the output printing resolution. As an approximate
    guideline, use `0.5` for 4 pixels/mm (display resolution),
    `1.0` for 12 pixels/mm and `1.5` for 16 pixels/mm (300 dpi == 12
    pixels/mm). These figures refer to the image raster, not the half-tone
    resolution. The default is `1.0`.

  ### Notes

  * The result for an image with an alpha band is computed into
    memory, because many such effects in a row would otherwise stop
    the VM. One that can be read only once, such as a `thumbnail/3`
    of a path, is not computed. See the
    [Performance](performance.md#pipeline-depth) guide.

  ### Returns

  * `{:ok, sharpened_image}`, or

  * `{:error, reason}`.

  ### Output sharpening

  For screen output sharpening the default options are recommended.
  Adjust `:sigma` for other output devices as required.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, sharpened} = Image.sharpen(image)
      iex> Image.shape(sharpened) == Image.shape(image)
      true

  """
  @doc subject: "Operation"
  @doc since: "0.35.0"

  @spec sharpen(image :: Vimage.t(), options :: Options.Sharpen.sharpen_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def sharpen(image, options \\ [])

  def sharpen(%Vimage{} = image, options) do
    with {:ok, options} <- Options.Sharpen.validate_options(options) do
      if has_alpha?(image) do
        sharpen_by_opacity(image, options)
      else
        do_sharpen(image, options)
      end
    end
  end

  def sharpen(image, _options) do
    invalid_argument(:sharpen, "image", image, "an image")
  end

  # See `blur_by_opacity/2`. libvips cuts the fractions off the premultiplied
  # colors when it converts them to `:labs`, so they are rounded first.
  defp sharpen_by_opacity(image, options) do
    format = Vimage.format(image)

    with {:ok, premultiplied} <- Operation.premultiply(image),
         {:ok, premultiplied} <- round_to_format(premultiplied, format),
         {:ok, sharpened} <- do_sharpen(premultiplied, options),
         {:ok, unpremultiplied} <- Operation.unpremultiply(sharpened),
         {:ok, rounded} <- round_to_format(unpremultiplied, format) do
      compute_if_repeatable(rounded)
    end
  end

  defp do_sharpen(image, options) do
    Operation.sharpen(image,
      sigma: options.sigma,
      x1: options.threshold,
      y2: options.max_brightening,
      y3: options.max_darkening,
      m1: options.flat_amount,
      m2: options.jagged_amount
    )
  end

  @doc """
  Sharpens an image or raises an exception.

  Selectively sharpens the `L` channel of a LAB image. `image`
  is converted to `:labs` for sharpening and then converted back
  to its original interpretation.

  In an image with an alpha band, each pixel's color counts in
  proportion to its opacity, so the color hidden by a transparent
  pixel does not show at an edge. The alpha band is left as it is.

  The operation performs a gaussian blur and subtracts from `image` to generate a
  high-frequency signal. This signal is passed through a lookup table formed
  from the five parameters and then added back to `image`.

  The lookup table is formed like this:

  ```
                      ^
                   y2 |          -----------
                      |         /
                      |        / slope m2
                      |    .../
              -x1     | ...   |
  -------------------...---------------------->
              |   ... |      x1
              |... slope m1
              /       |
             / m2     |
            /         |
           /          |
          /           |
         /            |
  ______/             | -y3
                      |
  ```

  Where:

  * `m1` is `:flat_amount`.

  * `m2` is `:jagged_amount`.

  * `x1` is `:threshold`.

  * `y2` is `:max_brightening`.

  * `y3` is `:max_darkening`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:jagged_amount` is the primary means of specifing how much
    sharpening to apply. Shaprening is applied to the jagged areas
    of the image. It is a float greater or equal to `0.0`
    with a default of `3.0`.

  * `:flat_amount` is the specifies how much
    sharpening to apply to flat areas of the image. It is a float
    greater or equal to `0.0` with a default of `0.0`.

  * `:threshold` indicates where the transition from the flat
    part of the image to the jaggy part of the image is to be
    considered on the curve. It is a float amount greater than
    or equal to `0.0` with a default of `2.0`.

  * `:max_brightening` specifies how much the image may be
    brightened as part of the sharpening process. It is a positive
    integer greater than or equal to `0`. The default is `10`.

  * `:max_darkening` specifies how much the image may be
    darkened as part of the sharpening process. It is a positive
    integer greater than or equal to `0`. The default is `20`.

  * `:sigma` changes the width of the sharpening fringe and can be
    adjusted according to the output printing resolution. As an approximate
    guideline, use `0.5` for 4 pixels/mm (display resolution),
    `1.0` for 12 pixels/mm and `1.5` for 16 pixels/mm (300 dpi == 12
    pixels/mm). These figures refer to the image raster, not the half-tone
    resolution. The default is `1.0`.

  ### Returns

  * `sharpened_image`, or

  * raises an exception.

  ### Output sharpening

  For screen output sharpening the default options are recommended.
  Adjust `:sigma` for other output devices as required.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> sharpened = Image.sharpen!(image, sigma: 1.0)
      iex> Image.shape(sharpened) == Image.shape(image)
      true

  """
  @doc subject: "Operation"
  @doc since: "0.35.0"

  @spec sharpen!(image :: Vimage.t(), options :: Options.Sharpen.sharpen_options()) ::
          Vimage.t() | no_return()

  def sharpen!(image, options \\ []) do
    case sharpen(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Sharpens an image with an unsharp mask.

  The difference between each pixel and the average of its
  neighbours is multiplied by `:amount` and added to the
  pixel. This is the sharpening of ImageMagick and Photoshop.

  Each color band is sharpened on its own, in the image's
  color space. To sharpen in linear light, call it inside
  `with_colorspace/3` with `:scrgb`. See `sharpen/2` to sharpen
  lightness only, with limits on how far a pixel can change.

  In an image with an alpha band, each pixel's color counts in
  proportion to its opacity, so the color hidden by a transparent
  pixel does not show at an edge. The alpha band is sharpened too,
  which gives what sharpening the image on an opaque background
  gives. See the `:alpha` option to leave it as it is.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:average` is how the neighbours of a pixel are weighed,
    either `:gaussian` or `:box`, where all count the same.
    The default is `:gaussian`.

  * `:sigma` is the width of the gaussian, a number in
    `0.01..1000`. A larger one sharpens coarser detail.
    `:box` does not use it. The default is `1.0`.

  * `:radius` is how many pixels on each side are averaged, an
    integer in `1..4000`. The default is four times `:sigma` for
    `:gaussian`, which never reaches further than that, and `1`
    (a 3x3 square) for `:box`. An average of 48 pixels or more
    is computed on a reduced image.

  * `:amount` is how much of the difference from the average is
    added back, a number in `-1000..1000`. A negative amount
    takes the difference away, which blurs: `-1` gives the
    average itself. The default is `1.0`.

  * `:threshold` is the smallest difference that is sharpened,
    a number in `0..1`. `1` is `65535` in a 16-bit image, `1.0`
    in an scRGB one and `255` in any other. It keeps noise in
    smooth areas from being sharpened. The default is `0.0`,
    which sharpens every difference.

  * `:alpha` is `:sharpen` to sharpen the alpha band with the
    colors, or `:keep` to leave it as it is. The default is
    `:sharpen`.

  ### Notes

  * The result for an image with an alpha band is computed into
    memory, because many such effects in a row would otherwise stop
    the VM. One that can be read only once, such as a `thumbnail/3`
    of a path, is not computed. See the
    [Performance](performance.md#pipeline-depth) guide.

  ### Returns

  * `{:ok, sharpened_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, sharpened} = Image.unsharp_mask(image, sigma: 1.5, threshold: 0.02)
      iex> Image.shape(sharpened) == Image.shape(image)
      true

  """
  @doc subject: "Operation", since: "1.1.0"

  @spec unsharp_mask(image :: Vimage.t(), options :: Options.UnsharpMask.unsharp_mask_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def unsharp_mask(image, options \\ [])

  def unsharp_mask(%Vimage{} = image, options) do
    with {:ok, options} <- Options.UnsharpMask.validate_options(options) do
      if has_alpha?(image) do
        unsharp_mask_by_opacity(image, options)
      else
        do_unsharp_mask(image, options)
      end
    end
  end

  def unsharp_mask(image, _options) do
    invalid_argument(:unsharp_mask, "image", image, "an image")
  end

  # See `blur_by_opacity/2`. The premultiplied image is a float image, so it is
  # only rounded at the end.
  defp unsharp_mask_by_opacity(image, options) do
    with {:ok, premultiplied} <- Operation.premultiply(image),
         {:ok, sharpened} <- unsharp_mask_premultiplied(premultiplied, options),
         {:ok, unpremultiplied} <- Operation.unpremultiply(sharpened),
         {:ok, rounded} <- round_to_format(unpremultiplied, Vimage.format(image)) do
      compute_if_repeatable(rounded)
    end
  end

  defp unsharp_mask_premultiplied(image, %{alpha: :sharpen} = options) do
    do_unsharp_mask(image, options)
  end

  defp unsharp_mask_premultiplied(image, %{alpha: :keep} = options) do
    without_alpha_band(image, &do_unsharp_mask(&1, options))
  end

  defp do_unsharp_mask(image, options) do
    with {:ok, average} <- local_average(image, options),
         {:ok, difference} <- Operation.subtract(image, average),
         {:ok, added} <- Operation.linear(difference, [options.amount], [0.0]),
         {:ok, sharpened} <- Operation.add(image, added),
         {:ok, sharpened} <- keep_below_threshold(sharpened, image, difference, options) do
      round_to_format(sharpened, Vimage.format(image))
    end
  end

  # The cost of a mask grows with its radius, so a wide one is applied to an
  # image reduced by an odd `factor`, with the weights of the pixels that each
  # reduced pixel stands for added up. See `float_blur/3`.
  defp local_average(image, %{radius: radius} = options) when radius < @reduced_average_radius do
    average_by(image, averaging_weights(options))
  end

  defp local_average(image, %{radius: radius} = options) do
    factor = 2 * div(radius, @reduced_average_radius) + 1
    half = div(factor, 2)

    weights =
      -radius..radius
      |> Enum.zip(averaging_weights(options))
      |> Enum.chunk_by(fn {distance, _weight} -> Integer.floor_div(distance + half, factor) end)
      |> Enum.map(fn pixels -> pixels |> Enum.map(&elem(&1, 1)) |> Enum.sum() end)

    on_reduced(image, factor, &average_by(&1, weights))
  end

  # One row of weights, which is applied across and then down.
  defp average_by(image, weights) do
    with {:ok, mask} <- VipsImage.new_matrix_from_array(length(weights), 1, [weights]) do
      Operation.convsep(image, mask, precision: :VIPS_PRECISION_FLOAT)
    end
  end

  defp averaging_weights(%{average: average, radius: radius} = options) do
    weights = Enum.map(-radius..radius, &averaging_weight(average, &1, options))
    total = Enum.sum(weights)
    Enum.map(weights, &(&1 / total))
  end

  defp averaging_weight(:box, _distance, _options) do
    1.0
  end

  defp averaging_weight(:gaussian, distance, %{sigma: sigma}) do
    :math.exp(-0.5 * :math.pow(distance / sigma, 2))
  end

  defp keep_below_threshold(sharpened, _image, _difference, %{threshold: threshold})
       when threshold == 0 do
    {:ok, sharpened}
  end

  defp keep_below_threshold(sharpened, image, difference, %{threshold: threshold}) do
    full_range = Image.Error.put_operation(Image.Pixel.alpha_for(image, :opaque), :unsharp_mask)

    with {:ok, full_range} <- full_range,
         {:ok, size} <- Operation.abs(difference),
         {:ok, large_enough?} <-
           Operation.relational_const(size, :VIPS_OPERATION_RELATIONAL_MOREEQ, [
             threshold * full_range
           ]) do
      Operation.ifthenelse(large_enough?, sharpened, image)
    end
  end

  @doc """
  Sharpens an image with an unsharp mask, or raises an exception.

  See `unsharp_mask/2`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:average` is how the neighbours of a pixel are weighed,
    either `:gaussian` or `:box`, where all count the same.
    The default is `:gaussian`.

  * `:sigma` is the width of the gaussian, a number in
    `0.01..1000`. A larger one sharpens coarser detail.
    `:box` does not use it. The default is `1.0`.

  * `:radius` is how many pixels on each side are averaged, an
    integer in `1..4000`. The default is four times `:sigma` for
    `:gaussian`, which never reaches further than that, and `1`
    (a 3x3 square) for `:box`. An average of 48 pixels or more
    is computed on a reduced image.

  * `:amount` is how much of the difference from the average is
    added back, a number in `-1000..1000`. A negative amount
    takes the difference away, which blurs: `-1` gives the
    average itself. The default is `1.0`.

  * `:threshold` is the smallest difference that is sharpened,
    a number in `0..1`. `1` is `65535` in a 16-bit image, `1.0`
    in an scRGB one and `255` in any other. It keeps noise in
    smooth areas from being sharpened. The default is `0.0`,
    which sharpens every difference.

  * `:alpha` is `:sharpen` to sharpen the alpha band with the
    colors, or `:keep` to leave it as it is. The default is
    `:sharpen`.

  ### Returns

  * `sharpened_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> sharpened = Image.unsharp_mask!(image, average: :box, amount: 2)
      iex> Image.shape(sharpened) == Image.shape(image)
      true

  """
  @doc subject: "Operation", since: "1.1.0"

  @spec unsharp_mask!(image :: Vimage.t(), options :: Options.UnsharpMask.unsharp_mask_options()) ::
          Vimage.t() | no_return()

  def unsharp_mask!(image, options \\ []) do
    case unsharp_mask(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Feather (blur the edges) of an image
  mask.

  Applies a gaussian blur to a one-band image
  or the alpha band of a multi-band image
  that can be used to smooth the blending of
  one image into another.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` that is either
    a single band image or an image with an alpha band.

  * `options` is a keyword list of options.

  ### Options

  * `:sigma` is the `float` size of the mask
    to use. A larger number makes the image more
    blurry. A range between `1.0` and `10.0`
    is normally appropriate. The default is
    `#{@default_blur_sigma}`.

  * `:min_amplitude` is a `float` that determines
    the accuracy of the mask. The default is `0.2`.
    A smaller number will generate a larger, more
    accurate mask.

  * `:precision` is `:integer` or `:float`. `:integer`
    rounds the mask to whole numbers, which is faster but
    coarse for a `:sigma` below about `3.0`. `:float` does
    not. For a true gaussian use `:float` with a
    `:min_amplitude` of `0.01`. With `:float`, `:sigma` is at
    most `1000`, and one of `8` or more with a `:min_amplitude`
    up to `0.05` is computed on a reduced image, which is much
    faster and within about one level in 255. The default is
    `:integer`.

  ### Returns

  * `{:ok, blurred_mask_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(50, 50, color: [0, 0, 255, 255])
      iex> {:ok, feathered} = Image.feather(image)
      iex> Image.shape(feathered)
      {50, 50, 4}

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec feather(image :: Vimage.t(), options :: Options.Blur.blur_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def feather(%Vimage{} = image, options \\ []) do
    # Feathering keeps the image's frame, but the single-band path crops and
    # re-embeds it, which would leave a cropped gain map, so the source's gain
    # map is reattached.
    validated = Options.Blur.validate_options(options)

    with {:ok, options} <- Image.Error.put_operation(validated, :feather) do
      image
      |> do_feather(options)
      |> GainMap.keep(image)
    end
  end

  defp do_feather(%Vimage{} = image, options) do
    margin = round(options.sigma * 2)

    cond do
      has_alpha?(image) ->
        {image, alpha} = split_alpha(image)

        with {:ok, feathered} <- do_feather(alpha, options) do
          Operation.bandjoin([image, feathered])
        end

      bands(image) == 1 and (width(image) <= 2 * margin or height(image) <= 2 * margin) ->
        message =
          "Image of size {#{width(image)}, #{height(image)}} is too small to feather " <>
            "with sigma #{inspect(options.sigma)}. The image must be larger than " <>
            "{#{2 * margin}, #{2 * margin}}"

        {:error,
         %Image.Error{
           reason: :image_too_small,
           operation: :feather,
           value: {width(image), height(image)},
           message: message
         }}

      bands(image) == 1 ->
        with {:ok, cropped} <-
               crop(image, margin, margin, width(image) - 2 * margin, height(image) - 2 * margin),
             {:ok, embedded} <-
               Operation.embed(cropped, margin, margin, width(image), height(image)) do
          do_blur(embedded, options)
        end

      true ->
        {:error,
         %Image.Error{
           reason: :no_alpha_band,
           operation: :feather,
           value: bands(image),
           message: "Image has no alpha band and is not a single band image"
         }}
    end
  end

  @doc """
  Feather (blur the edges) of an image
  mask returning an image or raising an
  exception.

  Applies a gaussian blur to a one-band image
  or the alpha band of a multi-band image
  that can be used to smooth the blending of
  one image into another.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` that is either
    a single band image or an image with an alpha band.

  * `options` is a keyword list of options.

  ### Options

  * `:sigma` is the `float` size of the mask
    to use. A larger number makes the image more
    blurry. A range between `1.0` and `10.0`
    is normally appropriate. The default is
    `#{@default_blur_sigma}`.

  * `:min_amplitude` is a `float` that determines
    the accuracy of the mask. The default is `0.2`.
    A smaller number will generate a larger, more
    accurate mask.

  * `:precision` is `:integer` or `:float`. `:integer`
    rounds the mask to whole numbers, which is faster but
    coarse for a `:sigma` below about `3.0`. `:float` does
    not. For a true gaussian use `:float` with a
    `:min_amplitude` of `0.01`. With `:float`, `:sigma` is at
    most `1000`, and one of `8` or more with a `:min_amplitude`
    up to `0.05` is computed on a reduced image, which is much
    faster and within about one level in 255. The default is
    `:integer`.

  ### Returns

  * `blurred_mask_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(50, 50, color: [0, 0, 255, 255])
      iex> feathered = Image.feather!(image)
      iex> Image.shape(feathered)
      {50, 50, 4}

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec feather!(image :: Vimage.t(), options :: Options.Blur.blur_options()) ::
          Vimage.t() | no_return()

  def feather!(%Vimage{} = image, options \\ []) do
    case feather(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns the average color of an image.

  The average is calculated for each band
  of an image and then combined.

  If the image has an alpha band, the average of each
  band is weighted by the alpha band so that transparent
  pixels do not contribute to the average. If the image
  is entirely transparent then the unweighted average of
  the color bands is returned.

  For integer band formats the averages are rounded to
  the nearest integer. For float band formats (such as
  images in the `:lab` or `:scrgb` colorspaces) the
  averages are returned unrounded.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, averages}` where `averages` is a list of average
    pixel values which can be interpreted as the average
    color of the image, or

  * `{:error, reason}`.

  ### Example

        iex> Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
        ...> |> Image.average()
        {:ok, [66, 86, 106]}

  """
  @doc since: "0.27.0"

  @spec average(Vimage.t()) :: {:ok, [number()]} | {:error, error()}
  def average(%Vimage{} = image) do
    {color, alpha} = split_alpha(image)

    case band_averages(color, alpha) do
      {:ok, averages} ->
        case band_format(color) do
          {type, _bits} when type in [:f, :c] -> {:ok, averages}
          _integer_format -> {:ok, Enum.map(averages, &round/1)}
        end

      {:error, raw} ->
        {:error, Image.Error.wrap(raw, operation: :average)}
    end
  end

  # With no alpha band, or an entirely transparent image, the unweighted
  # average of the color bands is the only meaningful answer. Otherwise
  # each band is weighted by the alpha band so that transparent pixels
  # do not contribute to the average.
  defp band_averages(color, nil) do
    collect_band_averages(color, &Operation.avg/1)
  end

  defp band_averages(color, alpha) do
    with {:ok, alpha_average} <- Operation.avg(alpha) do
      if alpha_average == 0.0 do
        collect_band_averages(color, &Operation.avg/1)
      else
        collect_band_averages(color, fn band ->
          with {:ok, weighted} <- Math.multiply(band, alpha),
               {:ok, average} <- Operation.avg(weighted) do
            {:ok, average / alpha_average}
          end
        end)
      end
    end
  end

  defp collect_band_averages(color, band_average_fun) do
    band_range(color)
    |> Enum.reduce_while({:ok, []}, fn index, {:ok, acc} ->
      case band_average_fun.(color[index]) do
        {:ok, average} -> {:cont, {:ok, [average | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, averages} -> {:ok, Enum.reverse(averages)}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Returns the average color of an image or
  raises and exception.

  The average is calculated for each band
  of an image and then combined.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * A list of average pixel values which can
    be interpreted as the average color of the
    image.

  ### Example

        iex> Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
        ...> |> Image.average!()
        [66, 86, 106]

  """
  @doc since: "0.27.0"

  @spec average!(Vimage.t()) :: [number()] | no_return()
  def average!(%Vimage{} = image) do
    case average(image) do
      {:ok, color} -> color
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Add an alpha band to an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `alpha_image` is any single-band image
    that will be added as an alpha image to
    `image`.

  OR

  * an opacity, which is any `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`,
    an integer in `0..255` as the same value in 8-bit notation, or
    `:transparent` / `:opaque`. The band added is scaled to `image`, so
    `:opaque` is `65535` on a 16-bit image, `1.0` on an scRGB one, and
    `255` everywhere else.

  ### Returns

  * `{:ok, image_with_added_alpha_band}`, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.new!(3, 3, color: [10, 20, 30])
      iex> {:ok, with_alpha} = Image.add_alpha(image, 128)
      iex> Image.get_pixel(with_alpha, 0, 0)
      {:ok, [10, 20, 30, 128]}

      iex> image = Image.new!(3, 3, color: [10, 20, 30])
      iex> {:ok, with_alpha} = Image.add_alpha(image, 0.5)
      iex> Image.get_pixel(with_alpha, 0, 0)
      {:ok, [10, 20, 30, 128]}

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec add_alpha(image :: Vimage.t(), alpha_image :: Vimage.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  @spec add_alpha(image :: Vimage.t(), opacity :: Image.Pixel.opacity()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def add_alpha(%Vimage{} = image, %Vimage{} = alpha_image) do
    cond do
      has_alpha?(image) ->
        {:error,
         %Image.Error{
           reason: :has_alpha_band,
           operation: :add_alpha,
           message: "Image already has an alpha band"
         }}

      bands(alpha_image) > 1 ->
        {:error,
         %Image.Error{
           reason: :wrong_band_count,
           operation: :add_alpha,
           value: bands(alpha_image),
           message: "Alpha image has more than one band"
         }}

      true ->
        Operation.bandjoin([image, alpha_image])
    end
  end

  def add_alpha(%Vimage{} = image, opacity) do
    with {:ok, alpha} <-
           Image.Error.put_operation(Image.Pixel.alpha_for(image, opacity), :add_alpha),
         {:ok, alpha_image} <-
           Image.new(image, bands: 1, color: [alpha], format: band_format(image)) do
      add_alpha(image, alpha_image)
    end
  end

  @doc """
  Add an alpha band to an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `alpha_image` is any single-band image
    that will be added as an alpha image to
    `image`.

  OR

  * `:color` which defines the color of the alpha
    image. This can be specified as a single integer
    which will be applied to all bands, or a list of
    integers representing the color for each
    band. The default is `0`, meaning black. The color
    can also be supplied as a CSS color name as a
    string or atom. For example: `:misty_rose`. See
    `Color.new/2` from the Color library.

  ### Note

  If `color` is provided then the alpha layer determines
  the level of transparency of `image`.

  White (RGB color 255) means that `image` will be opaque.
  Black (the default, RGB 0) means that `image` will be transparent.
  Other colors will determine the level of transparency
  between the two.

  ### Returns

  * `image_with_added_alpha_band`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(3, 3, color: [10, 20, 30])
      iex> with_alpha = Image.add_alpha!(image, :opaque)
      iex> Image.get_pixel(with_alpha, 0, 0)
      {:ok, [10, 20, 30, 255]}

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec add_alpha!(image :: Vimage.t(), alpha_image :: Vimage.t()) :: Vimage.t() | no_return()

  @spec add_alpha!(image :: Vimage.t(), opacity :: Image.Pixel.opacity()) ::
          Vimage.t() | no_return()

  def add_alpha!(%Vimage{} = image, alpha_image) do
    case add_alpha(image, alpha_image) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Split an image to separate the alpha band
  from the other image bands.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{image_without_alpha, alpha_band}`, or

  * `{image, nil}` if there is no
    alpha band detected.

  ### Examples

      iex> image = Image.new!(10, 10, color: [10, 20, 30, 255], bands: 4)
      iex> {without_alpha, alpha} = Image.split_alpha(image)
      iex> {Image.bands(without_alpha), Image.bands(alpha)}
      {3, 1}

      iex> image = Image.new!(10, 10, color: :blue)
      iex> {_image, alpha} = Image.split_alpha(image)
      iex> alpha
      nil

  """
  @doc subject: "Operation", since: "0.13.0"

  @spec split_alpha(image :: Vimage.t()) :: {bands :: Vimage.t(), alpha :: Vimage.t() | nil}
  def split_alpha(%Vimage{} = image) do
    if has_alpha?(image) do
      alpha_band = image[alpha_band(image)]
      image = Operation.extract_band!(image, 0, n: Image.bands(image) - 1)
      {image, alpha_band}
    else
      {image, nil}
    end
  end

  @doc """
  Compose two images together, or an image and a list of
  images compositions, to form a new image.

  ### Arguments

  * `base_image` is any `t:Vix.Vips.Image.t/0`.

  * `overlay_image` is any `t:Vix.Vips.Image.t/0` that will
    be composed over the top of `base_image`. It can also
    be a list of `t:composition/0`s that allow for multiple
    images to be composed in a single call.

  * `options` is a keyword list of options.

  ### Options for a single overlay image

  * `:blend_mode` is the manner in which the two
    images are composited. See `t:Image.BlendMode.t/0`.
    The default is `:over` which is the most common blend
    mode.

  * `:x` is the offset (0-based) which, if zero or positive,
    from the *left* of the `base_image`. If negative is is
    the offset from the *right* of the `base_image`.
    where the `overlay_image` will be placed. It may also be
    one of the keywords `:left`, `:right` or `:center`. The
    default is `:center`.

  * `:y` is the offset (0-based) which, if zero or positive,
    from the *top* of the `base_image`. If negative is is
    the offset from the *bottom* of the `base_image`.
    where the `overlay_image` will be placed.  It may also be
    one of the keywords `:top`, `:bottom` or `:middle`. The
    default is `:middle`.

  * `:linear` is a boolean that determines if the images are
    blended in linear light, as light mixes, instead of by their
    encoded values. A translucent edge or overlay comes out
    lighter. The default is `false`.

  ### Composition list options

  When `overlay_image` is an `image_list`, each entry in
  the list is either a `t:Vix.Vips.Image.t/0` or a
  `t:Image.composition_list/0`. A composition supports the specification
  of how a particular image is composed onto the base image.
  The `options` argument is used as the default options for
  each entry in the list; options set on an individual
  composition take precedence.

  `:linear` applies to the whole composition, so it can only be
  given in `options`.

  ### Color profiles

  An overlay is converted to the ICC profile of `base_image`, so it
  keeps its colors. See `Image.ICCProfile.match/3`.

  * `:x` describes the absolute `x` offset on the
    base image where this image will be placed. If
    this option is set to `:left`, `:center` or
    `:right` then the `x` position will be calculated
    relative to the base image. If `:x` is nil
    (the default) then the image will be placed according
    to the relative offset of the previously composed
    image using `:dx`.

  * `:y` describes the absolute `y` offset on the
    base image where this image will be placed. If
    this option is set to `:top`, `:middle` or
    `:bottom` then the `y` position will be calculated
    relative to the base image. If `:y` is nil
    (the default) then the image will be placed according
    to the relative offset of the previously composed
    image using `:dy`.

  * `:dx` describes the relative offset used to calculate
    the `x` value. `:dx` is an integer offset from the
    edge of the previously composed image. Which edge is
    determined by the `:x_baseline` option. If `:x` is also
    specified then `:x` is first calculated, then `:dx` is
    added to it. In this case, `:x_baseline` is ignored.

  * `:dy` describes the relative offset used to calculate
    the `y` value. `:dy` is an integer offset from the
    edge of the previously composed image. Which edge is
    determined by the `:y_baseline` option. If `:y` is also
    specified then `:y` is first calculated, then `:dy` is
    added to it. In this case, `:x_baseline` is ignored.

  * `:blend_mode` is the `t:Image.BlendMode.t/0` used when
    composing this image over its base image. The default
    is `:over` which is appropriate for most use cases.

  * `:x_baseline` establishes the baseline on the
    previously composed image from which `:dx` is
    calculated. The default is `:right`.

  * `:y_baseline` establishes the baseline on the
    previously composed image from which `:dy` is
    calculated. The default is `:bottom`.

  ### Notes

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  * The result has an alpha band and is in sRGB, whatever the
    colorspace of `base_image`. It is 16-bit if any of the images
    is, and greyscale if all of them are. With `linear: true` a
    `:scrgb` base image stays in `:scrgb`.

  ### Returns

  * `{:ok, composed_image}`, or

  * `{:error, reason}`.

  ### Examples

      # Compose images over a base image using
      # absolute coordinates from the base image
      # to place each overlay image.

      #=> {:ok, image} = Image.compose(base_image, polygon, x: :middle, y: :top)
      #=> {:ok, image} = Image.compose(image, explore_new, x: 260, y: 200)
      #=> {:ok, image} = Image.compose(image, places, x: 260, y: 260)
      #=> {:ok, image} = Image.compose(image, blowout, x: 260, y: 340)
      #=> {:ok, image} = Image.compose(image, start_saving, x: 260, y: 400)

      # Compose images over a base image
      # using a composition list and coordinates
      # that are either absolute with respect to the
      # base image or relative to the previously
      # composed image.

      #=> Image.compose(base_image, [
      ..>   {polygon, x: :center, y: :top},
      ..>   {explore_new, y_baseline: :top, x_baseline: :left, dx: 20, dy: 200},
      ..>   {places, dy: 10},
      ..>   {blowout, dy: 20},
      ..>   {start_saving, dy: 50}
      ..> ])

  """
  @doc subject: "Operation"

  @spec compose(
          base_image :: Vimage.t(),
          overlay_image :: Vimage.t(),
          options :: Options.Compose.t()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def compose(base_image, overlay_image_or_images, options \\ [])

  def compose(%Vimage{} = base_image, %Vimage{} = overlay_image, options) do
    x = Keyword.get(options, :x, :center)
    y = Keyword.get(options, :y, :middle)
    blend_mode = Keyword.get(options, :blend_mode)

    with {:ok, blend_mode} <-
           Image.Error.put_operation(Image.BlendMode.validate_blend_mode(blend_mode), :compose),
         {:ok, linear?} <- Compose.validate_linear(Keyword.get(options, :linear, false)),
         {:ok, x} <- validate_offset(:x, x),
         {:ok, y} <- validate_offset(:y, y) do
      {x, y} = xy_offset(base_image, overlay_image, x, y)
      compose_images([base_image, overlay_image], [blend_mode], [x], [y], linear?)
    end
  end

  @spec compose(
          base_image :: Vimage.t(),
          image_list :: composition_list(),
          options :: Options.Compose.t()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def compose(%Vimage{} = base_image, image_list, options) when is_list(image_list) do
    width = Image.width(base_image)
    height = Image.height(base_image)
    {linear, options} = Keyword.pop(options, :linear, false)
    default_options = Map.new(options)

    zipped =
      Enum.reduce_while(image_list, {0, 0, width, height, []}, fn
        %Vimage{} = image, {prev_x, prev_y, prev_width, prev_height, acc} ->
          build_composition(image, prev_x, prev_y, prev_width, prev_height, acc, default_options)

        {%Vimage{} = image, options}, {prev_x, prev_y, prev_width, prev_height, acc} ->
          composition_options = Map.merge(default_options, Map.new(options))

          build_composition(
            image,
            prev_x,
            prev_y,
            prev_width,
            prev_height,
            acc,
            composition_options
          )
      end)

    case zipped do
      {:error, reason} ->
        {:error, reason}

      {_x, _y, _height, _width, list} ->
        {overlay_images, x_list, y_list, blend_modes} = unzip_composition(list)

        with {:ok, linear?} <- Compose.validate_linear(linear) do
          compose_images([base_image | overlay_images], blend_modes, x_list, y_list, linear?)
        end
    end
  end

  # Every image is given the colors of the base image.
  defp compose_images(images, blend_modes, x_list, y_list, linear?) do
    with {:ok, images} <- ICCProfile.match_all(images),
         {:ok, composed} <- composite(images, blend_modes, x_list, y_list, linear?) do
      ICCProfile.replace_cmyk(composed)
    end
  end

  # The overlay would take on the base image's HDR boost, and what it covers
  # would still show in the gain map, so a gain map is removed from the result.
  defp composite(images, blend_modes, x_list, y_list, false) do
    images
    |> Operation.composite(blend_modes, x: x_list, y: y_list)
    |> covered()
  end

  # Blended in linear light, then converted to the color space the images give
  # without the option, which libvips chooses from all of them. Nothing is
  # computed to find it. A linear base image stays linear, so that its values
  # above 1.0 are kept.
  defp composite([base_image | _] = images, blend_modes, x_list, y_list, true) do
    options = [x: x_list, y: y_list, "compositing-space": :VIPS_INTERPRETATION_scRGB]

    with {:ok, encoded} <- composite(images, blend_modes, x_list, y_list, false),
         {:ok, linear} <- Operation.composite(images, blend_modes, options),
         {:ok, linear} <- covered({:ok, linear}) do
      if Vimage.interpretation(base_image) == :VIPS_INTERPRETATION_scRGB do
        {:ok, linear}
      else
        Operation.colourspace(linear, Vimage.interpretation(encoded))
      end
    end
  end

  defp build_composition(image, prev_x, prev_y, prev_width, prev_height, acc, options) do
    import Compose, only: [get_x: 6, get_y: 6]

    options = Map.merge(Compose.default_composite_options(), options)

    with :ok <- Compose.reject_linear(options),
         {:ok, x} <- get_x(image, prev_x, prev_width, options.x, options.dx, options.x_baseline),
         {:ok, y} <- get_y(image, prev_y, prev_height, options.y, options.dy, options.y_baseline),
         {:ok, blend_mode} <-
           Image.Error.put_operation(BlendMode.validate_blend_mode(options.blend_mode), :compose) do
      {:ok, [image, x, y, blend_mode]}
    end
    |> accumulate_compositions(image, acc)
  end

  defp unzip_composition(list) do
    Enum.reduce(list, {[], [], [], []}, fn
      [image, x, y, blend_mode], {images, xs, ys, blend_modes} ->
        {[image | images], [x | xs], [y | ys], [blend_mode | blend_modes]}
    end)
  end

  defp accumulate_compositions(composition, image, acc) do
    case composition do
      {:ok, composition} ->
        [_image, x, y | _rest] = composition
        {:cont, {x, y, Image.width(image), Image.height(image), [composition | acc]}}

      {:error, reason} ->
        {:halt, {:error, reason}}
    end
  end

  @doc """
  Compose two images together to form a new image or
  raise an exception.

  ### Arguments

  * `base_image` is any `t:Vix.Vips.Image.t/0`.

  * `overlay_image` is any `t:Vix.Vips.Image.t/0` that will
    be composed over the top of `base_image`.

  * `options` is a keyword list of options.

  ### Options

  * `:blend_mode` is the manner in which the two
    images are composited. See `t:Image.BlendMode.t/0`.
    The default is `:over` which is the most common blend
    mode.

  * `:x` is the offset (0-based) which, if zero or positive,
    from the *left* of the `base_image`. If negative is is
    the offset from the *right* of the `base_image`.
    where the `overlay_image` will be placed. It may also be
    one of the keywords `:left`, `:right` or `:center`. The
    default is `:center`.

  * `:y` is the offset (0-based) which, if zero or positive,
    from the *top* of the `base_image`. If negative is is
    the offset from the *bottom* of the `base_image`.
    where the `overlay_image` will be placed.  It may also be
    one of the keywords `:top`, `:bottom` or `:middle`. The
    default is `:middle`.

  * `:linear` is a boolean that determines if the images are
    blended in linear light, as light mixes, instead of by their
    encoded values. A translucent edge or overlay comes out
    lighter. The default is `false`.

  ### Composition list options

  When `overlay_image` is an `image_list`, each entry in
  the list is either a `t:Vix.Vips.Image.t/0` or a
  `t:Image.composition_list/0`. A composition supports the specification
  of how a particular image is composed onto the base image.
  The `options` argument is used as the default options for
  each entry in the list; options set on an individual
  composition take precedence.

  `:linear` applies to the whole composition, so it can only be
  given in `options`.

  ### Color profiles

  An overlay is converted to the ICC profile of `base_image`, so it
  keeps its colors. See `Image.ICCProfile.match/3`.

  * `:x` describes the absolute `x` offset on the
    base image where this image will be placed. If
    this option is set to `:left`, `:center` or
    `:right` then the `x` position will be calculated
    relative to the base image. If `:x` is nil
    (the default) then the image will be placed according
    to the relative offset of the previously composed
    image using `:dx`.

  * `:y` describes the absolute `y` offset on the
    base image where this image will be placed. If
    this option is set to `:top`, `:middle` or
    `:bottom` then the `y` position will be calculated
    relative to the base image. If `:y` is nil
    (the default) then the image will be placed according
    to the relative offset of the previously composed
    image using `:dy`.

  * `:dx` describes the relative offset used to calculate
    the `x` value. `:dx` is an integer offset from the
    edge of the previously composed image. Which edge is
    determined by the `:x_baseline` option. If `:x` is also
    specified then `:x` is first calculated, then `:dx` is
    added to it. In this case, `:x_baseline` is ignored.

  * `:dy` describes the relative offset used to calculate
    the `y` value. `:dy` is an integer offset from the
    edge of the previously composed image. Which edge is
    determined by the `:y_baseline` option. If `:y` is also
    specified then `:y` is first calculated, then `:dy` is
    added to it. In this case, `:x_baseline` is ignored.

  * `:blend_mode` is the `t:Image.BlendMode.t/0` used when
    composing this image over its base image. The default
    is `:over` which is appropriate for most use cases.

  * `:x_baseline` establishes the baseline on the
    previously composed image from which `:dx` is
    calculated. The default is `:right`.

  * `:y_baseline` establishes the baseline on the
    previously composed image from which `:dy` is
    calculated. The default is `:bottom`.

  ### Returns

  * `composed_image`, or

  * raises an exception.

  ### Examples

      # Compose images over a base image using
      # absolute  coordinates from the base image
      # to place each overlay image
      #=> base_image
      ..> |> Image.compose!(polygon, x: :middle, y: :top)
      ..> |> Image.compose!(explore_new, x: 260, y: 200)
      ..> |> Image.compose!(places, x: 260, y: 260)
      ..> |> Image.compose!(blowout, x: 260, y: 340)
      ..> |> Image.compose!(start_saving, x: 260, y: 400)

      # Compose images over a base image
      # using a composition list and coordinates
      # that are either absolute with respect to the
      # base image or relative to the previously
      # composed image
      #=> base_image
      ..> |> Image.compose!([
      ..>   {polygon, x: :center, y: :top},
      ..>   {explore_new, y_baseline: :top, x_baseline: :left, dx: 20, dy: 200},
      ..>   {places, dy: 10},
      ..>   {blowout, dy: 20},
      ..>   {start_saving, dy: 50}
      ..> ])

  """
  @doc subject: "Operation"

  @spec compose!(
          base_image :: Vimage.t(),
          overlay_image :: Vimage.t(),
          options :: Options.Compose.t()
        ) ::
          Vimage.t() | no_return()

  def compose!(base_image, image_or_image_list, options \\ [])

  def compose!(%Vimage{} = base_image, %Vimage{} = overlay_image, options) do
    case compose(base_image, overlay_image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @spec compose!(
          base_image :: Vimage.t(),
          image_list :: composition_list(),
          options :: Options.Compose.t()
        ) ::
          Vimage.t() | no_return()

  def compose!(%Vimage{} = base_image, image_list, options) when is_list(image_list) do
    case compose(base_image, image_list, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Join a list of images into a single image.

  The images are converted to the ICC profile of the first one, so
  they keep their colors. See `Image.ICCProfile.match/3`.

  ### Arguments

  * `image_list` is a non-empty list of `t:Vix.Vips.Image.t/0`
    images.

  * `options` is a keyword list of options.

  ### Options

  * `:across` is an integer number of images in the
    horizontal direction of the grid. The default is `1`.

  * `:vertical_spacing` determines the height in pixels of
    each image row. The default, `0`, means that the row
    height is the maximum height of the
    images in `image_list`.

  * `:horizontal_spacing` determines the width in pixels of
    each image in a row. The default, `0`, means
    that the width is the maximum width of the
    images in `image_list`.

  * `:vertical_align` is `:bottom`, `:middle` or `:top`.
    The default is `:bottom`.

  * `:horizontal_align` is `:left`, `:center` or `:right`.
    The default is `:left`.

  * `:background` is the color that fills any pixels generated
    between images. This can be specified as a single integer
    which will be applied to all bands, or a list of integers
    representing the color for each band. The color can also be
    supplied as a CSS color name as a string or atom (for example
    `:misty_rose`), a hex string, or `:average`. Wrap it as
    `{color, opacity: o}` for a transparent or semi-transparent fill.
    See `Image.Pixel.to_pixel/2` for the full range of accepted
    color forms.

    If omitted, `libvips`' native all-zeros fill is used:
    transparent for images with an alpha band, black otherwise.

  * `:shim` is the number of pixels of spacing between
    images in the grid. The default is `0`.

  ### Returns

  * `{:ok, joined_image}`, or

  * `{:error, reason}`.

  ### Notes

  `Image.join/2` lays out the list of images in a grid.
  The grid is `:across` images across and however high
  is necessary to use up all of `image_list`.  Images are
  set down left-to-right and top-to-bottom.

  Each input image is placed with a box of size `:horizontal_spacing`
  by `:vertical_spacing` pixels and cropped. These default
  to the largest width and largest height of the input images.

  Space between images is filled with `:background`, which defaults
  to `:transparent` (transparent for images with an alpha band,
  black otherwise).

  Images are positioned within their `:horizontal_spacing` by
  `:vertical_spacing` box at `:vertical_align` of `:bottom`,
  `:middle` or `:top` and by `:horizontal_align` of `:left`,
  `:center` or `:right`. The defaults are `:bottom`, `:left`.

  The gain map of an UltraHDR image is removed, so the result is
  written as an SDR image. See the
  [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Example

      iex> red = Image.new!(2, 2, color: [255, 0, 0])
      iex> blue = Image.new!(2, 2, color: [0, 0, 255])
      iex> {:ok, joined} = Image.join([red, blue], across: 2)
      iex> Image.shape(joined)
      {4, 2, 3}
      iex> Image.get_pixel(joined, 0, 0)
      {:ok, [255, 0, 0]}
      iex> Image.get_pixel(joined, 2, 0)
      {:ok, [0, 0, 255]}

  """
  @spec join(image_list :: list(Vimage.t()), options :: Options.Join.join_options()) ::
          {:ok, joined_image :: Vimage.t()} | {:error, error()}

  def join(image_list, options \\ [])

  def join([%Vimage{} = first | _rest] = image_list, options) do
    # A joined image takes the first image's gain map, which no longer fits
    # the joined frame, so it is removed.
    with {:ok, options} <- Options.Join.validate_options(first, options),
         {:ok, images} <- match_joined(image_list) do
      images
      |> Operation.arrayjoin(options)
      |> GainMap.drop()
    end
  end

  def join([], _options) do
    message = "Cannot join an empty list of images"
    {:error, %Image.Error{reason: :invalid_argument, operation: :join, value: [], message: message}}
  end

  # Anything but an image in the list is for libvips to refuse.
  defp match_joined(images) do
    if Enum.all?(images, &is_struct(&1, Vimage)) do
      ICCProfile.match_all(images)
    else
      {:ok, images}
    end
  end

  @doc """
  Join a list of images into a single image or raises
  an exception.

  ### Arguments

  * `image_list` is a non-empty list of `t:Vix.Vips.Image.t/0`
    images.

  * `options` is a keyword list of options.

  ### Options

  * `:across` is an integer number of images in the
    horizontal direction of the grid. The default is `1`.

  * `:vertical_spacing` determines the height in pixels of
    each image row. The default, `0`, means that the row
    height is the maximum height of the
    images in `image_list`.

  * `:horizontal_spacing` determines the width in pixels of
    each image in a row. The default, `0`, means
    that the width is the maximum width of the
    images in `image_list`.

  * `:vertical_align` is `:bottom`, `:middle` or `:top`.
    The default is `:bottom`.

  * `:horizontal_align` is `:left`, `:center` or `:right`.
    The default is `:left`.

  * `:background` is the color that fills any pixels generated
    between images. This can be specified as a single integer
    which will be applied to all bands, or a list of integers
    representing the color for each band. The color can also be
    supplied as a CSS color name as a string or atom (for example
    `:misty_rose`), a hex string, or `:average`. Wrap it as
    `{color, opacity: o}` for a transparent or semi-transparent fill.
    See `Image.Pixel.to_pixel/2` for the full range of accepted
    color forms.

    If omitted, `libvips`' native all-zeros fill is used:
    transparent for images with an alpha band, black otherwise.

  * `:shim` is the number of pixels of spacing between
    images in the grid. The default is `0`.

  ### Returns

  * `joined_image`, or

  * raises an exception.

  ### Notes

  `Image.join!/2` lays out the list of images in a grid.
  The grid is `:across` images across and however high
  is necessary to use up all of `image_list`.  Images are
  set down left-to-right and top-to-bottom.

  Each input image is placed with a box of size `:horizontal_spacing`
  by `:vertical_spacing` pixels and cropped. These default
  to the largest width and largest height of the input images.

  Space between images is filled with `:background`, which defaults
  to `:transparent` (transparent for images with an alpha band,
  black otherwise).

  Images are positioned within their `:horizontal_spacing` by
  `:vertical_spacing` box at `:vertical_align` of `:bottom`,
  `:middle` or `:top` and by `:horizontal_align` of `:left`,
  `:center` or `:right`. The defaults are `:bottom`, `:left`.

  The gain map of an UltraHDR image is removed, so the result is
  written as an SDR image. See the
  [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Example

      iex> red = Image.new!(2, 2, color: [255, 0, 0])
      iex> blue = Image.new!(2, 2, color: [0, 0, 255])
      iex> joined = Image.join!([red, blue, red, blue], across: 2)
      iex> Image.shape(joined)
      {4, 4, 3}

  """
  @spec join!(image_list :: list(Vimage.t()), options :: Options.Join.join_options()) ::
          joined_image :: Vimage.t() | no_return()

  def join!(image_list, options \\ []) when is_list(image_list) do
    case join(image_list, options) do
      {:ok, joined_image} -> joined_image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Create a meme image from a base image and
  one or two lines of text.

  The size of the text is determined by the size
  of the base image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` over which
    the meme text will be composed.

  * `headline` is the top line of the meme text.

  * `options` is a keyword list of options.

  ### Options

  * `:text` is the second line of text at the bottom of the
    meme image. The default is `""`.

  * `:text_size` is the size of the bottom text in points.
    The default is calculated proportional to the size of the
    image.

  * `:headline_size` is the size of the headline text in points.
    The default is calculated proportional to the size of the
    image.

  * `:font` is the name of the font family to be applied.
    The default is `"Anton"`, a display face in the style of
    Impact that is included with `Image` under the SIL Open Font
    License, so the default meme looks the same on every system.

  * `:font_file` is the path name to a font file that will be
    loaded. The default is `:default` which will load the included
    `Anton` font if the font family is `"Anton"`. If the font family
    is not `"Anton"` and the `:font_file` is `:default` then the
    font displayed is resolved by the underlying operating system.
    If `:font_file` is a string, then it is expected to be a valid
    font file. If `:font_file` is set to a path then the `:font` option
    should also be set to the correct font name.
    On macOS a font file, the bundled `Anton` included, takes effect
    only when `PANGOCAIRO_BACKEND=fc` is set; see "Fonts" in
    `Image.Text`.

  * `:weight` is the font weight to be rendered. The options
    are `:ultralight`, `:light`, `:normal`, `:bold`, `:ultrabold`,
    and `:heavy`. The default `:bold`.

  * `:transform` determines how the text is presented. The
    options are `:upcase`, `:downcase`, `:capitalize` and `:none`.
    The default is `:upcase`.

  * `:color` is an RGB color of the text. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is `:white`.

  * `:outline_color` is an RGB color of the text outline. The
    color can be an integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is `:black`.

  * `:margin` is the width of the margin in pixels. The margin is
    applied to both the left and right sides of the image. The
    default is calculated proportional to the size of the
    image.

  ### Returns

  * `{:ok, meme_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(200, 100, color: :blue)
      iex> {:ok, meme} = Image.meme(image, "One Does Not Simply")
      iex> {Image.width(meme), Image.height(meme)} == {Image.width(image), Image.height(image)}
      true

  """
  @doc subject: "Generator", since: "0.13.0"

  @spec meme(image :: Vimage.t(), headline :: String.t(), options :: Options.Meme.meme_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def meme(image, headline, options \\ [])

  def meme(%Vimage{} = image, headline, options) when is_binary(headline) do
    with {:ok, options} <- Options.Meme.validate_options(image, options),
         {:ok, width} <- text_box_width(image, options),
         {:ok, headline} <- text_overlay(headline, options.headline_size, width, options),
         {:ok, text} <- text_overlay(options.text, options.text_size, width, options),
         {:ok, with_headline} <- compose(image, headline, headline_location(image, headline)) do
      compose(with_headline, text, text_location(image, text))
    end
  end

  def meme(%Vimage{} = _image, headline, _options) do
    invalid_argument(:meme, "headline", headline, "a binary")
  end

  @doc """
  Return a meme image from a base image and
  one or two lines of text or raise an exception.

  The size of the text is determined by the size
  of the base image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` over which
    the meme text will be composed.

  * `headline` is the top line of the meme text.

  * `options` is a keyword list of options.

  ### Options

  * `:text` is the second line of text at the bottom of the
    meme image. The default is `""`.

  * `:text_size` is the size of the bottom text in points.
    The default is calculated proportional to the size of the
    image.

  * `:headline_size` is the size of the headline text in points.
    The default is calculated proportional to the size of the
    image.

  * `:font` is the name of the font family to be applied.
    The default is `"Anton"`, a display face in the style of
    Impact that is included with `Image` under the SIL Open Font
    License, so the default meme looks the same on every system.

  * `:font_file` is the path name to a font file that will be
    loaded. The default is `:default` which will load the included
    `Anton` font if the font family is `"Anton"`. If the font family
    is not `"Anton"` and the `:font_file` is `:default` then the
    font displayed is resolved by the underlying operating system.
    If `:font_file` is a string, then it is expected to be a valid
    font file. If `:font_file` is set to a path then the `:font` option
    should also be set to the correct font name.
    On macOS a font file, the bundled `Anton` included, takes effect
    only when `PANGOCAIRO_BACKEND=fc` is set; see "Fonts" in
    `Image.Text`.

  * `:weight` is the font weight to be rendered. The options
    are `:ultralight`, `:light`, `:normal`, `:bold`, `:ultrabold`,
    and `:heavy`. The default `:bold`.

  * `:justify` is a boolean indicating if the headline and text
    are to be justified. If `true` then space is added between
    words so that both edges of each line are aligned with both
    margins. The default is `false`.

  * `:transform` determines how the text is presented. The
    options are `:upcase`, `:downcase`, `:capitalize` and `:none`.
    The default is `:upcase`.

  * `:color` is an RGB color of the text. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is `:white`.

  * `:outline_color` is an RGB color of the text outline. The
    color can be an integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is `:black`.

  * `:margin` is the width of the margin in pixels. The margin is
    applied to both the left and right sides of the image. The
    default is calculated proportional to the size of the
    image.

  ### Returns

  * `meme_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(200, 100, color: :blue)
      iex> meme = Image.meme!(image, "One Does Not Simply")
      iex> {Image.width(meme), Image.height(meme)} == {Image.width(image), Image.height(image)}
      true

  """
  @doc subject: "Generator", since: "0.13.0"

  @spec meme!(image :: Vimage.t(), headline :: String.t(), options :: Options.Meme.meme_options()) ::
          Vimage.t() | no_return()

  def meme!(%Vimage{} = image, headline, options \\ []) do
    case meme(image, headline, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  defp text_box_width(image, %{margin: margin}) do
    {:ok, width(image) - 2 * margin}
  end

  defp text_overlay("", _size, _width, _options) do
    Operation.black(1, 1)
  end

  defp text_overlay(text, size, width, %{font: font} = options) do
    text = "<b>" <> transform(text, options.transform) <> "</b>"
    font = "#{font} #{size}"

    text_options =
      [font: font, width: width, align: :VIPS_ALIGN_CENTRE]
      |> maybe_add_fontfile(options[:fontfile])

    with {:ok, {text, _}} <- Operation.text(text, text_options) do
      outline(text, options)
    end
  end

  @doc false
  def maybe_add_fontfile(options, nil) do
    options
  end

  def maybe_add_fontfile(options, font_file) do
    Keyword.put(options, :fontfile, font_file)
  end

  defp outline(image, %{color: color, outline_color: outline_color} = options) do
    radius = round(options.headline_size / 10)
    width = width(image) + 2 * radius
    height = height(image) + 2 * radius

    with {:ok, text} <- Operation.embed(image, radius, radius, width, height),
         {:ok, black} <- Operation.black(radius * 2 + 1, radius * 2 + 1),
         {:ok, grey} <- Math.add(black, 128),
         {:ok, circle_mask} <- Draw.circle(grey, radius, radius, radius, fill: true, color: :white),
         {:ok, dilated} <- Operation.morph(text, circle_mask, :VIPS_OPERATION_MORPHOLOGY_DILATE),
         {:ok, outlined} <- blur(dilated, sigma: 0.5, min_amplitude: 0.1),
         {:ok, background_text} <- colored_text(outlined, outline_color),
         {:ok, foreground_text} <- colored_text(text, color) do
      compose(background_text, foreground_text)
    end
  end

  # Fills a single-band text mask with a color, keeping the mask as alpha.
  defp colored_text(mask, color) do
    with {:ok, fill} <- new(mask, color: color, bands: 3),
         {:ok, joined} <- Operation.bandjoin([fill, mask]) do
      Operation.copy(joined, interpretation: :VIPS_INTERPRETATION_sRGB)
    end
  end

  defp transform(text, :none) do
    text
  end

  defp transform(text, :capitalize) do
    String.capitalize(text)
  end

  defp transform(text, :upcase) do
    String.upcase(text)
  end

  defp transform(text, :downcase) do
    String.downcase(text)
  end

  defp bandjoin(image, nil) do
    {:ok, image}
  end

  defp bandjoin(image, other) do
    Operation.bandjoin([image, other])
  end

  defp headline_location(image, text) do
    x = round((width(image) - width(text)) / 2)
    y = round(height(image) * @headline_distance_from_top)
    [x: x, y: y]
  end

  defp text_location(image, text) do
    x = round((width(image) - width(text)) / 2)
    y = round(height(image) - height(text) - height(image) * @text_distance_from_bottom)
    [x: x, y: y]
  end

  @doc """
  Returns the filename for an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * The pathname from which the image was opened,
    a synthetic name (such as `"temp-1"`) for images
    created with `Image.new/2`, or `nil` if there is
    no associated path. `nil` is returned for streamed
    images and images created from a memory buffer.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> image |> Image.filename() |> Path.basename()
      "Kip_small.jpg"

  """
  @doc subject: "Image info"

  @spec filename(image :: Vimage.t()) :: Path.t() | nil
  def filename(%Vimage{} = image) do
    Vix.Vips.Image.filename(image)
  rescue
    e in RuntimeError ->
      if e.message == "null_value" do
        nil
      else
        reraise e, __STACKTRACE__
      end
  end

  @doc """
  Returns the EXIF data for an image as a
  map.

  Only a subset of EXIF data is returned but
  its a substantial subset.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, exif_map}` where `exif_map` is a map
    of selected EXIF data, or

  * `{:error, %Image.Error{reason: :no_exif}}` if the image
    has no EXIF data, or

  * `{:error, %Image.Error{reason: :invalid_exif}}` if its
    EXIF data cannot be read.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, exif} = Image.exif(image)
      iex> is_map(exif)
      true
      iex> exif.make
      "Canon"

  """
  @doc subject: "Metadata"

  @spec exif(Vimage.t()) :: {:ok, map()} | {:error, error()}
  def exif(%Vimage{} = image) do
    case VipsImage.header_value(image, "exif-data") do
      {:ok, exif_blob} -> exif_from_blob(exif_blob)
      {:error, reason} -> metadata_error(reason, :no_exif, :exif, "EXIF")
    end
  end

  # JPEG and WebP carry the EXIF TIFF data after an "Exif\\0\\0" prefix.
  # PNG's eXIf chunk carries the bare TIFF data, starting with its byte
  # order mark.
  defp exif_from_blob(<<"Exif"::binary, 0::16, exif::binary>>) do
    exif_from_tiff(exif)
  end

  defp exif_from_blob(<<byte_order::binary-size(2), _rest::binary>> = exif)
       when byte_order in ["II", "MM"] do
    exif_from_tiff(exif)
  end

  defp exif_from_blob(_blob) do
    invalid_exif()
  end

  defp exif_from_tiff(exif) do
    exif
    |> Exif.extract_exif()
    |> Image.Error.put_operation(:exif)
  end

  defp invalid_exif do
    {:error, %Image.Error{reason: :invalid_exif, message: "Invalid Exif data", operation: :exif}}
  end

  # libvips reports a field the image does not have as "No such field".
  defp metadata_error(%Image.Error{reason: "No such field"}, reason, operation, name) do
    {:error,
     Image.Error.exception(
       reason: reason,
       operation: operation,
       message: "The image has no #{name} metadata"
     )}
  end

  defp metadata_error(raw, _reason, operation, _name) do
    {:error, Image.Error.wrap(raw, operation: operation)}
  end

  @doc """
  Returns the XMP data for an image as a
  map.

  Only a selected set of XMP data is returned.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, xmp_map}` where `xmp_map` is a map
    of selected XMP data, or

  * `{:error, %Image.Error{reason: :no_xmp}}` if the image
    has no XMP data, or

  * `{:error, %Image.Error{reason: :invalid_xmp}}` if its
    XMP data cannot be read.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, xmp} = Image.xmp(image)
      iex> xmp.artist
      "Kip Cole"

  """
  @doc subject: "Metadata"

  @spec xmp(Vimage.t()) :: {:ok, map()} | {:error, error()}
  def xmp(%Vimage{} = image) do
    case VipsImage.header_value_as_string(image, "xmp-data") do
      {:ok, xmp_blob} -> xmp_from_blob(xmp_blob)
      {:error, reason} -> metadata_error(reason, :no_xmp, :xmp, "XMP")
    end
  end

  defp xmp_from_blob(xmp_blob) do
    case Base.decode64(xmp_blob) do
      {:ok, xmp_binary} -> xmp_from_packet(xmp_binary)
      :error -> invalid_xmp("XMP payload is not base64-encoded")
    end
  end

  defp xmp_from_packet(xmp_binary) do
    xmp_binary
    |> Xmp.extract_xmp()
    |> Image.Error.put_operation(:xmp)
  end

  defp invalid_xmp(message) do
    {:error, %Image.Error{reason: :invalid_xmp, message: message, operation: :xmp}}
  end

  @doc """
  Returns the IPTC data for an image as a map.

  IPTC carries captions, keywords, credits and locations, and is
  also where some platforms write identifiers: Facebook writes an
  `FBMD…` string to `:special_instructions` and an identifier to
  `:original_transmission_reference`. See `Image.Iptc.extract_iptc/1`
  for how the datasets are named and decoded.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, iptc_map}` where `iptc_map` maps each IPTC dataset
    name to its value, or

  * `{:error, %Image.Error{reason: :no_iptc}}` if the image
    has no IPTC data, or

  * `{:error, %Image.Error{reason: :invalid_iptc}}` if its
    IPTC data cannot be read.

  ### Examples

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, iptc} = Image.iptc(image)
      iex> iptc.by_line
      ["Kip Cole"]
      iex> iptc.date_created
      ~D[2004-08-18]

      iex> {:ok, image} = Image.new(16, 16)
      iex> {:error, %Image.Error{reason: :no_iptc}} = Image.iptc(image)

  """
  @doc subject: "Metadata", since: "0.74.0"

  @spec iptc(Vimage.t()) :: {:ok, map()} | {:error, error()}
  def iptc(%Vimage{} = image) do
    case VipsImage.header_value(image, "iptc-data") do
      {:ok, iptc_blob} -> Image.Error.put_operation(Iptc.extract_iptc(iptc_blob), :iptc)
      {:error, reason} -> metadata_error(reason, :no_iptc, :iptc, "IPTC")
    end
  end

  @doc """
  Returns the width of an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * The image width as an integer.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> Image.width(image)
      300

  """
  @doc subject: "Image info"

  @spec width(image :: Vimage.t()) :: pos_integer()
  def width(%Vimage{} = image) do
    Vimage.width(image)
  end

  @doc """
  Returns the height of an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * The image height as an integer.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> Image.height(image)
      328

  """
  @doc subject: "Image info"

  @spec height(image :: Vimage.t()) :: pos_integer()
  def height(%Vimage{} = image) do
    Vimage.height(image)
  end

  @doc """
  Returns the band format of an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * The band format of the image in `Nx` notation.

  ### Example

        iex> image = Image.open!("./test/support/images/Singapore-2016-09-5887.jpg")
        iex> Image.band_format(image)
        {:u, 8}

  """
  @doc subject: "Image info"
  @doc since: "0.35.0"

  @spec band_format(image :: Vimage.t()) :: Image.BandFormat.t()
  def band_format(%Vimage{} = image) do
    image
    |> Vix.Vips.Image.format()
    |> Image.BandFormat.nx_format!()
  end

  @doc """
  Returns the range of permissable values
  as a tuple for each pixel in an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{min_value, max_value}` where `min_value` and
    `max_value` are integers for unsigned images and
    floats for signed images. Float and complex images
    have a nominal range of `{0.0, 1.0}`.

  ### Example

        iex> image = Image.open!("./test/support/images/Singapore-2016-09-5887.jpg")
        iex> Image.range(image)
        {0, 255}

  """
  @doc since: "0.35.0"
  @doc subject: "Image info"

  @spec range(image :: Vimage.t()) :: {non_neg_integer() | float(), non_neg_integer() | float()}
  def range(%Vimage{} = image) do
    case band_format(image) do
      {:u, bits} -> {0, 2 ** bits - 1}
      {:s, bits} -> {-1.0 * 2 ** (bits - 1), 2 ** (bits - 1) - 1.0}
      {:f, _bits} -> {0.0, 1.0}
      {:c, _bits} -> {0.0, 1.0}
    end
  end

  @doc """
  Return the number of bands in an image.

  A band is sometimes referred to as a
  channel.

  Note than bands are 0-indexed. That is, the
  first band is band 0, the second band is
  band 1 and so on.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * An integer number of bands in the image.

  ### Examples

      iex> Image.bands(Image.new!(10, 10, color: :white))
      3

      iex> Image.bands(Image.new!(10, 10, color: [10, 20, 30, 255]))
      4

  """
  @doc subject: "Image info"

  @spec bands(image :: Vimage.t()) :: pos_integer()
  def bands(%Vimage{} = image) do
    Vimage.bands(image)
  end

  @doc """
  Returns the number of pages in an image.

  Animated images will return an integer representing
  the number of animated frames. Normal images will
  return `1`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `integer` number of pages in the `image`.

  ### Examples

      iex> image = Image.open!("./test/support/images/animated.webp")
      iex> Image.pages(image)
      12

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> Image.pages(image)
      1

  """
  @doc subject: "Image info", since: "0.38.0"

  @spec pages(image :: Vimage.t()) :: pos_integer()
  def pages(%Vimage{} = image) do
    case VipsImage.header_value(image, "n-pages") do
      {:ok, pages} -> pages
      {:error, _reason} -> 1
    end
  end

  @doc """
  Returns the shape of an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * The image shape as a tuple of
    `{width, height, bands}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> Image.shape(image)
      {1000,542, 3}

  """
  @doc subject: "Image info", since: "0.9.0"

  @spec shape(image :: Vimage.t() | MutableImage.t()) ::
          {width :: pos_integer(), height :: pos_integer(), bands :: pos_integer()}

  def shape(%image_type{} = image) when is_image(image_type) do
    {width(image), height(image), bands(image)}
  end

  @doc """
  Returns the width and height at which an image is displayed.

  A browser or image viewer turns an image by its EXIF
  orientation, so an image with orientation 5, 6, 7 or 8 is
  shown with its width and height swapped. An animated image
  opened with `pages: :all` is shown one page at a time.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{width, height}` as displayed. An image with no
    orientation, or an orientation outside `1..8`, is treated
    as orientation 1.

  ### Examples

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> Image.display_size(image)
      {300, 328}

      iex> image = Image.open!("./test/support/images/animated.webp", pages: :all)
      iex> Image.display_size(image)
      {400, 400}

  """
  @doc subject: "Image info", since: "1.3.0"

  @spec display_size(image :: Vimage.t()) :: {width :: pos_integer(), height :: pos_integer()}

  def display_size(%Vimage{} = image) do
    width = width(image)
    height = displayed_page_height(image)

    if orientation(image) in 5..8 do
      {height, width}
    else
      {width, height}
    end
  end

  defp displayed_page_height(image) do
    height = height(image)

    case VipsImage.header_value(image, "page-height") do
      {:ok, page_height}
      when is_integer(page_height) and page_height > 0 and page_height < height and
             rem(height, page_height) == 0 ->
        page_height

      _other ->
        height
    end
  end

  defp orientation(image) do
    case VipsImage.header_value(image, "orientation") do
      {:ok, orientation} when orientation in 1..8 -> orientation
      _other -> 1
    end
  end

  @doc """
  Returns the image colorspace.

  The colorspace is how `Image` understands
  the image data. For example, `:srgb`, `:cmyk` or
  `:bw`.

  For most common web applications, the
  colorspace will be `:srgb`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * The image colorspace as an atom.

  ### Notes

  * See also `Image.Interpretation.known_interpretations/0`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> Image.colorspace(image)
      :srgb

  """
  @doc subject: "Image info", since: "0.9.0"

  @spec colorspace(image :: Vimage.t()) :: Image.Interpretation.t()
  def colorspace(%Vimage{} = image) do
    image
    |> Vix.Vips.Image.interpretation()
    |> Image.Interpretation.decode_interpretation()
  end

  @doc """
  Flip an image horizontally or vertically.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `direction` is either `:horizontal` or
    `:vertical`.

  ### Notes

  * The gain map of an UltraHDR image is transformed with the image,
    so its HDR rendition stays aligned. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  * An animation opened with `pages: :all` is flipped as one tall
    image, so a vertical flip also reverses the order of its
    pages. Use `map_join_pages/2` to flip each page.

  ### Returns

  * `{:ok, flipped_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> red_dot = Image.new!(1, 1, color: [255, 0, 0])
      iex> {:ok, image} = Image.embed(red_dot, 3, 1, background: [0, 0, 255], x: 0, y: 0)
      iex> {:ok, flipped} = Image.flip(image, :horizontal)
      iex> Image.get_pixel(flipped, 2, 0)
      {:ok, [255, 0, 0]}

  """
  @doc subject: "Operation"

  @spec flip(image :: Vimage.t(), direction :: :vertical | :horizontal) ::
          {:ok, Vimage.t()} | {:error, error()}

  def flip(%Vimage{} = image, :vertical) do
    flip_with_gain_map(image, :VIPS_DIRECTION_VERTICAL)
  end

  def flip(%Vimage{} = image, :horizontal) do
    flip_with_gain_map(image, :VIPS_DIRECTION_HORIZONTAL)
  end

  def flip(%Vimage{} = _image, direction) do
    message =
      "Invalid flip direction. Must be :vertical or :horizontal. Found #{inspect(direction)}"

    {:error,
     %Image.Error{reason: :invalid_argument, operation: :flip, value: direction, message: message}}
  end

  defp flip_with_gain_map(image, direction) do
    image
    |> Operation.flip(direction)
    |> GainMap.carry(image, fn gain_map, _scale -> Operation.flip(gain_map, direction) end)
  end

  @doc """
  Flip an image horizontally or vertically returning
  a flipped image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `direction` is either `:horizontal` or
    `:vertical`.

  ### Notes

  * An animation opened with `pages: :all` is flipped as one tall
    image, so a vertical flip also reverses the order of its
    pages. Use `map_join_pages/2` to flip each page.

  ### Returns

  * `flipped_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 10, color: :blue)
      iex> flipped = Image.flip!(image, :vertical)
      iex> Image.shape(flipped)
      {20, 10, 3}

  """
  @doc subject: "Operation"

  @spec flip!(image :: Vimage.t(), direction :: :vertical | :horizontal) ::
          Vimage.t() | no_return()

  def flip!(%Vimage{} = image, direction) do
    case flip(image, direction) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Resize an image.

  If the intent is to thumbnail an image then `Image.thumbnail/3`
  is recommended since it applies a very efficient downsizing
  algorithm for that use case.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `scale` is a float scale factor.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` defines which resampling kernel to apply.
    The options are `:nearest`, `:linear`, `:cubic`,
    `:mitchell`, `:lanczos2` or `:lanczos3` (the default).

  * `:vertical_scale` is a float indicating the scaling
    factor of the vertical axis. In specified, then `scale`
    is applied only to the horizontal axis.

  ### Notes

  * The gain map of an UltraHDR image is transformed with the image,
    so its HDR rendition stays aligned. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  * Each page of an animation opened with `pages: :all` is
    resized on its own, so it stays an animation.

  ### Returns

  * `{:ok, resized_image}`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(100, 50, color: :red)
      iex> {:ok, resized} = Image.resize(image, 2)
      iex> Image.shape(resized)
      {200, 100, 3}

  """

  @doc subject: "Resize", since: "0.13.0"

  @spec resize(Vimage.t(), scale :: number(), options :: Resize.resize_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def resize(image, scale, options \\ [])

  def resize(%Vimage{} = image, scale, options) when is_number(scale) and scale >= 0 do
    with {:ok, options} <- Resize.validate_options(options) do
      image
      |> resize_pages(scale, options)
      |> GainMap.carry(image, &resize_gain_map(&1, &2, scale, options))
    end
  end

  def resize(%Vimage{} = _image, scale, _options) do
    invalid_argument(
      :resize,
      "scale",
      scale,
      "a number greater than or equal to 0"
    )
  end

  defp resize_pages(image, scale, options) do
    resizer = fn page -> premultiplied(page, &Operation.resize(&1, scale, options)) end
    each_page(image, :resize, resizer)
  end

  # Each page of an animation is sized on its own, so that its height stays
  # a whole number of rows and no page shows at the edge of the next.
  defp each_page(image, operation, resizer) do
    case page_layout(image, operation) do
      {:ok, {count, _page_height} = layout} when count > 1 ->
        with {:ok, pages} <- page_failure(map_pages(image, layout, resizer), operation),
             {:ok, joined} <- join(pages, across: 1) do
          put_page_headers(joined, count, div(height(joined), count))
        end

      _single_page ->
        resizer.(image)
    end
  end

  # Pre-multiply the alpha so that resizing does not bleed the colour of
  # transparent pixels into the others, then un-premultiply and recast to
  # the image's band format.
  defp premultiplied(image, resizer) do
    if has_alpha?(image) do
      band_format = Vix.Vips.Image.format(image)

      with {:ok, premultiplied} <- Operation.premultiply(image),
           {:ok, resized} <- resizer.(premultiplied),
           {:ok, unpremultiplied} <- Operation.unpremultiply(resized) do
        Operation.cast(unpremultiplied, band_format)
      end
    else
      resizer.(image)
    end
  end

  # The gain map is resized by the same factors as the image so it keeps its
  # resolution relative to the image. A linear kernel matches what libvips'
  # own thumbnail uses for gain maps.
  defp resize_gain_map(gain_map, _scale, scale, options) do
    gain_map_options =
      options
      |> Keyword.take([:vscale])
      |> Keyword.put(:kernel, :VIPS_KERNEL_LINEAR)

    Operation.resize(gain_map, scale, gain_map_options)
  end

  @doc """
  Resize an image or raise an exception.

  If the intent is to thumbnail an image then `Image.thumbnail/3`
  is recommended since it applies a very efficient downsizing
  algorithm for that use case.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `scale` is a float scale factor.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` defines which resampling kernel to apply.
    The options are `:nearest`, `:linear`, `:cubic`,
    `:mitchell`, `:lanczos2` or `:lanczos3` (the default).

  * `:vertical_scale` is a float indicating the scaling
    factor of the vertical axis. In specified, then `scale`
    is applied only to the horizontal axis.

  ### Notes

  * Each page of an animation opened with `pages: :all` is
    resized on its own, so it stays an animation.

  ### Returns

  * `resized_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(100, 50, color: :red)
      iex> resized = Image.resize!(image, 0.5)
      iex> Image.shape(resized)
      {50, 25, 3}

  """

  @doc subject: "Resize", since: "0.14.0"

  @spec resize!(Vimage.t(), scale :: number(), options :: Resize.resize_options()) ::
          Vimage.t() | no_return()

  def resize!(%Vimage{} = image, scale, options \\ []) do
    case resize(image, scale, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Pixelates an image.

  Pixelation is the process of reducing the image
  resolution while retaining the image dimensions.
  Each block has the mean color of the pixels it covers.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `scale` is the scale factor to apply to
    the image when it is pixelated. This means that
    one "pixel" is about `1 / scale` pixels wide and
    high: a whole number of them fills the image. A
    scale of `1` or more leaves the image as it is.
    The default is `#{@pixelate_scale}`.

  ### Returns

  * `{:ok, pixelated_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, pixelated} = Image.pixelate(image)
      iex> Image.bands(pixelated)
      3

  """
  @doc subject: "Operation", since: "0.14.0"

  @spec pixelate(image :: Vimage.t(), scale :: number()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def pixelate(image, scale \\ @pixelate_scale)

  def pixelate(%Vimage{} = image, scale) when is_number(scale) and scale >= 1 do
    {:ok, image}
  end

  def pixelate(%Vimage{} = image, scale) when is_number(scale) and scale > 0 do
    width = width(image)
    height = single_page_height(image, :pixelate)
    columns = block_count(width, scale)
    rows = block_count(height, scale)

    pixelator = &pixelate_page(&1, columns, rows)

    image
    |> each_page(:pixelate, pixelator)
    |> GainMap.carry(image, &pixelate_gain_map(&1, &2, columns, rows))
    |> EmbeddedPreview.drop()
  end

  def pixelate(%Vimage{} = _image, scale) do
    invalid_argument(:pixelate, "scale", scale, "a number greater than 0")
  end

  # The height of one page, which for an image without pages is its own.
  defp single_page_height(image, operation) do
    case page_layout(image, operation) do
      {:ok, {_count, page_height}} -> page_height
      {:error, _no_pages} -> height(image)
    end
  end

  # The blocks along a side. The image is enlarged from this whole number, and
  # not by `1 / scale`, so that it comes back to exactly the size it had.
  defp block_count(side, scale) do
    max(round(side * scale), 1)
  end

  defp pixelate_page(page, columns, rows) do
    with {:ok, blocks} <- premultiplied(page, &average_blocks(&1, columns, rows)) do
      repeat_pixels(blocks, width(page), height(page))
    end
  end

  # One pixel for each block, with the mean colour of the block. The kernels
  # of `resize/3` also weigh in the pixels around a block, and a libvips
  # shrink is a mean only over a whole number of pixels. So each side is
  # first enlarged, by repeating pixels, to a whole number for each block.
  defp average_blocks(image, columns, rows) do
    width_samples = block_samples(width(image), columns)
    height_samples = block_samples(height(image), rows)

    with {:ok, wide} <- repeat_pixels(image, columns * width_samples, height(image)),
         {:ok, narrow} <- Operation.shrinkh(wide, width_samples),
         {:ok, tall} <- repeat_pixels(narrow, columns, rows * height_samples) do
      Operation.shrinkv(tall, height_samples)
    end
  end

  # A block of a fractional number of pixels needs enough samples to weigh
  # the pixels at its edges by the part of them it covers.
  defp block_samples(side, count) when rem(side, count) == 0 do
    div(side, count)
  end

  defp block_samples(side, count) do
    block = side / count
    repeats = ceil(@block_samples / block)
    ceil(block) * min(repeats, @max_pixel_repeats)
  end

  # Enlarges an image by repeating its pixels. Each new pixel is read at its
  # centre: at its corner, as a nearest-neighbour `resize/3` reads it, rounding
  # can move every row by one, even when only the width changes. A centre on
  # the line between two pixels is nudged off it, or rounding would choose.
  defp repeat_pixels(image, width, height) do
    if width == width(image) and height == height(image) do
      {:ok, image}
    else
      enlarge_by_repeating(image, width, height)
    end
  end

  defp enlarge_by_repeating(image, width, height) do
    horizontal_scale = width / width(image)
    vertical_scale = height / height(image)

    with {:ok, nearest} <- Interpolate.new("nearest") do
      Operation.affine(image, [horizontal_scale, 0.0, 0.0, vertical_scale],
        interpolate: nearest,
        extend: :VIPS_EXTEND_COPY,
        oarea: [0, 0, width, height],
        idx: @pixel_nudge - 0.5 / horizontal_scale,
        idy: @pixel_nudge - 0.5 / vertical_scale
      )
    end
  end

  # The gain map gets the blocks of the image and keeps its own size.
  defp pixelate_gain_map(gain_map, _scale, columns, rows) do
    width = width(gain_map)
    height = height(gain_map)
    columns = min(columns, width)
    rows = min(rows, height)

    with {:ok, blocks} <- average_blocks(gain_map, columns, rows) do
      repeat_pixels(blocks, width, height)
    end
  end

  @doc """
  Pixelates an image or raise an exception.

  Pixelation is the process of reducing the image
  resolution while retaining the image dimensions.
  Each block has the mean color of the pixels it covers.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `scale` is the scale factor to apply to
    the image when it is pixelated. This means that
    one "pixel" is about `1 / scale` pixels wide and
    high: a whole number of them fills the image. A
    scale of `1` or more leaves the image as it is.
    The default is `#{@pixelate_scale}`.

  ### Returns

  * `pixelated_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> pixelated = Image.pixelate!(image)
      iex> Image.bands(pixelated)
      3

  """
  @doc subject: "Operation", since: "0.14.0"

  @spec pixelate!(image :: Vimage.t(), scale :: number()) ::
          Vimage.t() | no_return()

  def pixelate!(%Vimage{} = image, scale \\ @pixelate_scale) do
    case pixelate(image, scale) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Thumbnail an image to fit or fill a bounding box.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    pathname to an image file.

  * `length` is the integer length of the longest
    side of the resulting image after resizing. It can
    also be of the form "<width>x<height>". That
    is, a string with the width and height separated
    by an `x`. The `<height>` may be omitted in which
    case it is the same as providing an integer length.

  * `options` is a keyword list of options.

  ### Options

  * `:crop` determines if the strategy is "resize to fit"
    (crop is `:none`) or "resize to fill" (when the crop
    option is not `:none`). The value may be one of
    `:none`, `:center`, `:entropy`, `:attention`, `:low`
    or `:high`. The default is `:none`. See also `t:Image.Options.Crop.crop_focus/0`.

  * `:height` - Size to this height. Default is to maintain
    the image aspect ratio unless `resize: :force` is set. If
    `resize; :force` is set then the default `:height` is the
    height of `image`.

  * `:fit` sets the `:crop` and `:resize` options to align
    with the CSS [object-fit](https://www.w3schools.com/css/css3_object-fit.asp)
    property. Note that using the `:fit` option overwrites the
    options `:crop` and `:resize`. Since options are processed in
    the order in which they are presented, `:crop` and `:resize`
    may still be force set if they are after the `:fit` option.
    `:fit` takes one of the following values:

    * `:fill` - the image is resized to fill the given dimension.
      If necessary, the image will be stretched or squished to fit.
      This is the same as setting `resize: :force`. Note that is
      `:height` is not specified it will be the same height as `image`.

    * `:contain` - the image keeps its aspect ratio, but is resized
      to fit within the given dimension. This is the same as
      setting `crop: :none` and `resize: :both`.

    * `:cover` - the image keeps its aspect ratio and fills the given
      dimensions. The image will be clipped to fit. Clipping will default to
      `:center` unless `:crop` is already set to a value other
      than `:none`. This is the same as setting `crop: :center`
      (if `:crop` is not already set) and `resize: :both`.

  * `:autorotate` is a boolean indicating if the image should
    be autorotated based upon the image metadata. The default
    is `true`.

  * `:intent` indicates the rendering intent. The default
    is `:relative`. See also `t:Image.render_intent/0`.

  * `:export_icc_profile` indicates the icc profile to be attached
    to the resized image. The value may be an inbuilt profile (`:srgb`,
    `:p3`, `:cmyk`, `:adobe_rgb` or `:apple_rgb`), the name of an
    icc profile in the systems
    profile directory or a full path to an icc profile file. The
    default is to export the icc profile of the resized image if
    there is one.

  * `:import_icc_profile` indicates the icc profile to be attached
    to the input image. The value may be an inbuilt profile (`:srgb`,
    `:p3`, `:cmyk`, `:adobe_rgb` or `:apple_rgb`), the name of an
    icc profile in the systems
    profile directory or a full path to an icc profile file. The
    default is to use the icc profile of the input image if
    there is one.

  * `:linear` is a boolean indicating of the image should
    be resized in linear space. The default `false`. Shrinking is
    normally done in sRGB colourspace. Set linear to shrink in
    linear light colourspace instead. This can give better results,
    but can also be far slower, since tricks like JPEG shrink-on-load
    cannot be used in linear space.

  * `:resize` determines if an image may be only upsized, only
    downsized, both or a forced aspect ratio is applied. The value
    may be one of `:up`, `:down`, `:both` or `:force`. The default
    is `:both`.

  * `:fail_on` sets how bad a file may be before loading it fails,
    as for `Image.open/2`: one of `:none`, `:truncated`, `:error`
    or `:warning`. The default is `:none`. It applies when
    `image_or_path` is a path, since the thumbnail then loads the
    file; for an image, set it when the image is opened. As with
    `Image.open/2`, the failure is reported when the thumbnail's
    pixels are computed, for example when it is written.

  ### Notes

  * When `image_or_path` is a pathname, libvips uses any
    shrink-on-load support the file's loader offers. That makes
    thumbnailing from a path considerably faster than opening the
    image first, and it is the recommended form, but the result
    streams from the file rather than living in memory. It can be
    consumed once: a second write of the same thumbnail fails with
    `"Failed to write extracted region to memory"`. Pass it through
    `copy_memory/1` to get an image a pipeline can run over
    repeatedly.

  * The gain map of an UltraHDR image is transformed with the image,
    so its HDR rendition stays aligned. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, thumbnailed_image}`, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, thumbnail} = Image.thumbnail(image, 100)
      iex> Image.shape(thumbnail)
      {91, 100, 3}

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, thumbnail} = Image.thumbnail(image, "50x50", crop: :center)
      iex> Image.shape(thumbnail)
      {50, 50, 3}

  """
  @doc subject: "Resize"

  @spec thumbnail(Vimage.t(), length :: pos_integer(), options :: Thumbnail.thumbnail_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def thumbnail(image_or_path, length, options \\ [])

  def thumbnail(%Vimage{} = image, length, options) when is_size(length) do
    with {:ok, options} <- Thumbnail.validate_options(options) do
      image
      |> Operation.thumbnail_image(length, options)
      |> without_cropped(options)
    end
  end

  @spec thumbnail(Path.t(), length :: pos_integer(), options :: Thumbnail.thumbnail_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def thumbnail(image_path, length, options) when is_binary(image_path) and is_size(length) do
    with {:ok, options} <- Thumbnail.validate_options(options),
         {:ok, _path} <- file_exists?(image_path, :thumbnail) do
      image_path
      |> Operation.thumbnail(length, options)
      |> without_cropped(options)
    end
  end

  @spec thumbnail(
          Vimage.t() | Path.t(),
          dimensions :: binary(),
          options :: Thumbnail.thumbnail_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def thumbnail(image_or_path, dimensions, options) when is_binary(dimensions) do
    with {:ok, length, options} <- Thumbnail.validate_dimensions(dimensions, options) do
      thumbnail(image_or_path, length, options)
    end
  end

  def thumbnail(%Vimage{} = _image, length, _options) do
    invalid_thumbnail_length(length)
  end

  def thumbnail(image_path, length, _options) when is_binary(image_path) do
    invalid_thumbnail_length(length)
  end

  def thumbnail(image_or_path, _length, _options) do
    invalid_argument(
      :thumbnail,
      "image",
      image_or_path,
      "an image or the path to an image file"
    )
  end

  # A thumbnail that fills its box is cropped to it, and the previews of the
  # image would still show what was cut off.
  defp without_cropped(result, options) do
    if Keyword.get(options, :crop, :VIPS_INTERESTING_NONE) == :VIPS_INTERESTING_NONE do
      result
    else
      EmbeddedPreview.drop(result)
    end
  end

  defp invalid_thumbnail_length(length) do
    invalid_argument(
      :thumbnail,
      "length",
      length,
      "a positive integer or a \"<width>x<height>\" string"
    )
  end

  @doc """
  Thumbnail an image to fit or fill a bounding box
  returning an image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    pathname to an image file.

  * `length` is the integer length of the longest
    side of the resulting image after resizing. It c
    an also be of the form "<width>x<height>". That
    is, a string with the width and height separated
    by an `x`. The `<height>` may be omitted in which
    case it is the same as providing an integer length.

  * `options` is a keyword list of options.
    See `Image.thumbnail/3`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> thumbnail = Image.thumbnail!("./test/support/images/Kip_small.jpg", 100)
      iex> Image.shape(thumbnail)
      {91, 100, 3}

  """
  @doc subject: "Resize"

  @spec thumbnail!(
          Vimage.t() | Path.t(),
          length_or_dimensions :: pos_integer() | binary(),
          options :: Thumbnail.thumbnail_options()
        ) ::
          Vimage.t() | no_return()

  def thumbnail!(image_or_path, length_or_dimensions, options \\ []) do
    case thumbnail(image_or_path, length_or_dimensions, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns an image that is guaranteed to be resident in memory.

  Most `Image` functions build a pipeline that libvips evaluates
  lazily, streaming pixels from the source as they are needed. That
  is what keeps memory use low, and for a pipeline consumed once it
  is exactly what is wanted.

  Some sources can only be streamed once. The most common is
  `thumbnail/3` given a pathname, which uses the loader's
  shrink-on-load support: writing such an image a second time fails
  with `"Failed to write extracted region to memory"`. Copying it to
  memory first makes it reusable.

  The other reason to reach for it is pipeline depth. A loop that
  accumulates operations without evaluating them builds a pipeline
  that is walked recursively when it finally is, and a long enough
  chain exhausts the stack and takes the VM down. See the
  [Performance](performance.md) guide for the measured limits and for
  how often to flatten.

  Use this when an image is consumed more than once or a chain is
  growing long, not by default. A memory copy is the one thing that
  defeats libvips' streaming, and for a large image it can be costly
  — thumbnailing can enlarge as well as shrink.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, memory_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> thumbnail = Image.thumbnail!("./test/support/images/Kip_small.png", 90)
      iex> {:ok, reusable} = Image.copy_memory(thumbnail)
      iex> {:ok, first} = Vix.Vips.Image.write_to_binary(reusable)
      iex> {:ok, second} = Vix.Vips.Image.write_to_binary(reusable)
      iex> first == second
      true

  """
  @doc subject: "Operation", since: "0.73.0"

  @spec copy_memory(image :: Vimage.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def copy_memory(%Vimage{} = image) do
    VipsImage.copy_memory(image)
  end

  @doc """
  Returns an image that is guaranteed to be resident in memory, or
  raises on error.

  See `copy_memory/1` for argument documentation and for when to
  reach for it.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> thumbnail = Image.thumbnail!("./test/support/images/Kip_small.png", 90)
      iex> reusable = Image.copy_memory!(thumbnail)
      iex> Vix.Vips.Image.write_to_binary(reusable) == Vix.Vips.Image.write_to_binary(reusable)
      true

  """
  @doc subject: "Operation", since: "0.73.0"

  @spec copy_memory!(image :: Vimage.t()) :: Vimage.t() | no_return()
  def copy_memory!(%Vimage{} = image) do
    case copy_memory(image) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Make a circular, squircular or square image intended to be used
  as an avatar image.

  The image is resized and all metadata is removed
  from the image. The image will be cropped to a square
  shape and then depending on the `:shape` option
  a circular or squircular mask may be applied.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. The
    default is `[shape: :circle, crop: :center, size: #{Image.Options.Avatar.default_avatar_size()}]`.

  ### Options

  * `:size` is the diameter in pixels of the avatar (in the case of
    `shape: :circle` or `shape; :squircle`. It is the width/height in
    pixels in the case of a `shape: :square` avatar.
    The default value is `#{Image.Options.Avatar.default_avatar_size()}`.

  * `:shape` defines shape of the avatar
    which can be either `:circle` (the default), `:squircle`
    or `:square`.  In each case the image is first
    cropped to a square shape. Then if the
    format is `:circle` or `:squircle` an appropriate image
    mask is applied.

  * `:crop` is one of `:center`, `:entropy`,
    `:attention`, `:low`, `:high`. The default is `:center`.
    For details see `t:Image.Options.Crop.crop_focus/0`.

  ### Returns

  * `{:ok, avatar_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(300, 200, color: [0, 100, 200])
      iex> {:ok, avatar} = Image.avatar(image)
      iex> Image.shape(avatar)
      {180, 180, 4}

  """
  @doc subject: "Generator"

  @spec avatar(Vimage.t(), options :: Options.Avatar.avatar_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def avatar(image, options \\ [])

  def avatar(%Vimage{} = image, options) do
    with {:ok, options} <- Options.Avatar.validate_options(options),
         {:ok, size} <- calculate_size_from_option(image, options[:size]),
         {:ok, image} <- thumbnail(image, size, thumbnail_options(options)),
         {:ok, flattened} <- flatten(image) do
      do_avatar(flattened, size, options[:shape])
    end
  end

  def avatar(image_path, options) when is_binary(image_path) do
    with {:ok, options} <- Options.Avatar.validate_options(options),
         {:ok, image_path} <- file_exists?(image_path, :avatar),
         {:ok, thumbnail} <- thumbnail(image_path, options[:size], thumbnail_options(options)),
         {:ok, image} <- maybe_resize(thumbnail, options[:size]),
         {:ok, flattened} <- flatten(image) do
      do_avatar(flattened, options[:size], options[:shape])
    end
  end

  @doc """
  Make a circular, squircular or square image intended to be used
  as an avatar image or raise an exception.

  The image is resized and all metadata is removed
  from the image. The image will be cropped to a square
  shape and then depending on the `:shape` option
  a circular or squirclar mask may be applied.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. The
    default is `[shape: :circle, crop: :center, size: #{Image.Options.Avatar.default_avatar_size()}]`.

  ### Options

  * `:size` is the diameter in pixels of the avatar (in the case of
    `shape: :circle` or `shape; :squircle`. It is the width/height in
    pixels in the case of a `shape: :square` avatar.
    The default value is `#{Image.Options.Avatar.default_avatar_size()}`.

  * `:shape` defines shape of the avatar
    which can be either `:circle` (the default), `:squircle`
    or `:square`.  In each case the image is first
    cropped to a square shape. Then if the
    format is `:circle` or `:squircle` an appropriate image
    mask is applied.

  * `:crop` is one of `:center`, `:entropy`,
    `:attention`, `:low`, `:high`. The default is `:center`.
    For details see `t:Image.Options.Crop.crop_focus/0`.

  ### Returns

  * `avatar_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(300, 200, color: [0, 100, 200])
      iex> avatar = Image.avatar!(image, shape: :square, size: 100)
      iex> Image.shape(avatar)
      {100, 100, 3}

  """
  @doc subject: "Generator"

  @spec avatar!(Vimage.t(), options :: Options.Avatar.avatar_options()) ::
          Vimage.t() | no_return()

  def avatar!(image, options \\ []) do
    case avatar(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # All avatars start out square then a mask is
  # applied to form the final shape.

  defp do_avatar(image, size, :square) do
    with {:ok, squared} <- center_crop(image, size, size) do
      remove_avatar_metadata(squared)
    end
  end

  defp do_avatar(image, size, :squircle) do
    with {:ok, squared} <- center_crop(image, size, size),
         {:ok, image} <- squircle(squared) do
      remove_avatar_metadata(image)
    end
  end

  defp do_avatar(image, size, :circle) do
    with {:ok, squared} <- center_crop(image, size, size),
         {:ok, image} <- circle(squared) do
      remove_avatar_metadata(image)
    end
  end

  # thumbnail/2 takes a size argument but its to establish the
  # length of the *maximum* side. We need the size of the *minimum*
  # size

  defp calculate_size_from_option(image, size) do
    width = Image.width(image)
    height = Image.height(image)

    if width < size || height < size do
      {:ok, round(size * max(width, height) / min(width, height))}
    else
      {:ok, size}
    end
  end

  # when thumnailing an image froma a file path we cannot
  # know the length of the small size so we have to potentially
  # resize the image after thumbnailing.

  defp maybe_resize(image, size) do
    width = Image.width(image)
    height = Image.height(image)

    if width < size || height < size do
      scale = max(width, height) / min(width, height)
      resize(image, scale)
    else
      {:ok, image}
    end
  end

  defp thumbnail_options(options) do
    options
    |> Keyword.delete(:shape)
    |> Keyword.delete(:size)
  end

  @doc """
  Crop an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `left` is the left edge of the crop area as an
    integer or a float in the range `-1.0..1.0`.
    If `left` is an integer it is the absolute number
    of pixels. If `left` is a float it's a fraction of the width
    of the image. If `left` is zero or positive it is measured
    from the left edge of the image. If it's negative it places
    the right edge of the crop area that far in from the right
    edge of the image, so `-10` with a width of `20` crops the
    20 pixels that end 10 pixels from the right edge. `left` may
    also be one of `:left`, `:center` and `:right`
    indicating the crop is relative to the left, center
    or right of the image.

  * `top` is the top edge of the crop area as an
    integer or a float in the range `-1.0..1.0`.
    If `top` is an integer it is the absolute number of
    pixels. If `top` is a float it's a fraction of the height
    of the image. If `top` is zero or positive it is measured
    from the top edge of the image. If it's negative it places
    the bottom edge of the crop area that far in from the bottom
    edge of the image. `top` may
    also be one of `:top`, `:middle` and `:bottom`
    indicating the crop is relative to the top, middle
    or bottom of the image.

  * `width` is the width of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `width` is an integer it is the absolute
    number of pixels. If `width` is a float it's the fraction
    of the original image width.

  * `height` is the height of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `height` is an integer it's the absolute number
    of pixels. If `height` is a float it's the fraction
    of the original image height.

  ### Notes

  * `left` is 0-indexed. That is, the leftmost
    edge of the image starts at `0`.

  * `top` is 0-indexed. That is, the topmost
    edge of the image starts at `0`.

  * If the image has multiple pages, like an animated
    `.gif` or `.webp` then each page is extracted,
    cropped and then the image reassembled. Positions
    and sizes are resolved against the height of one
    page, not the height of all pages together.

  * When the size is a fraction and the position is a
    fraction or a symbol, the box's two edges are rounded
    to pixels and its size is their difference. Boxes that
    tile an image (halves, thirds) then meet without a gap
    or an overlap, but a size can be one pixel smaller or
    larger than `round(fraction * image_size)`. A fractional
    size with a pixel position is `round(fraction * image_size)`.

  * The gain map of an UltraHDR image is transformed with the image,
    so its HDR rendition stays aligned. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  * The previews in the metadata of the image, such as its EXIF
    thumbnail, are dropped, since they still show what is cropped
    away.

  ### Returns

  * `{:ok, cropped_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(100, 50, color: :red)
      iex> {:ok, cropped} = Image.crop(image, 10, 5, 40, 30)
      iex> Image.shape(cropped)
      {40, 30, 3}

  """

  # The shenanigans below is to avoid infinite recursion or
  # hard-to-explain errors if `Image.map_join_pages/2` is called with
  # `Image.crop/5` as its function argument.

  @doc subject: "Crop"

  @spec crop(
          image :: Vimage.t(),
          left :: x_location(),
          top :: y_location(),
          width :: pos_integer() | float(),
          height :: pos_integer() | float()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def crop(%Vimage{} = image, left, top, width, height) do
    frame_height = crop_frame_height(image)
    dims = {width(image), frame_height}

    with {left, top, width, height} <- Options.Crop.normalize_box(dims, left, top, width, height) do
      image
      |> crop_pages(left, top, width, height, frame_height)
      |> GainMap.carry(image, &crop_gain_map(&1, &2, {left, top, width, height}))
      |> EmbeddedPreview.drop()
    end
  end

  # The box is resolved against one frame: a page of a multi-page
  # image (an animated GIF or WebP opened with `pages: :all`), or
  # the whole image otherwise.
  defp crop_frame_height(image) do
    case page_layout(image, :crop) do
      {:ok, {_count, page_height}} -> page_height
      {:error, _reason} -> height(image)
    end
  end

  defp crop_pages(image, left, top, width, height, frame_height) do
    if frame_height == height(image) do
      Operation.extract_area(image, left, top, width, height)
    else
      do_map_join_pages(image, &Operation.extract_area(&1, left, top, width, height))
    end
  end

  defp crop_gain_map(gain_map, scale, {left, top, width, height}) do
    {gain_left, gain_top, gain_width, gain_height} =
      GainMap.scale_area(scale, gain_map, left, top, width, height)

    Operation.extract_area(gain_map, gain_left, gain_top, gain_width, gain_height)
  end

  @doc """
  Crop an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `quadrilateral` is a list of four 2-tuples
    representing the points of the bounding rectangle. The
    points must be ordered as `[top_left, top_right, bottom_right, bottom_left]`
    Each point is of the form `{x, y}` where `x` is the
    0-based offset from the left of the image and `y` is
    the 0-based offset from the top of the image.

  ### Returns

  * `{:ok, cropped_image}`, or

  * `{:error, reason}`. The reason is `:out_of_bounds` when
    a corner lies outside the image, including a negative
    corner.

  ### Note

  The bounding box must be a rectangle, not an
  arbitrary quadrilateral. If required, use `Image.warp_perspective/4`
  prior to cropping.

  ### Example

      iex> image = Image.new!(100, 50, color: :red)
      iex> {:ok, cropped} = Image.crop(image, [{10, 5}, {49, 5}, {49, 34}, {10, 34}])
      iex> Image.shape(cropped)
      {40, 30, 3}

  """
  @doc subject: "Crop", since: "0.28.0"

  @spec crop(Vimage.t(), quadrilateral()) :: {:ok, Vimage.t()} | {:error, error()}
  def crop(%Vimage{} = image, [top_left, top_right, bottom_right, bottom_left] = quadrilateral)
      when is_rectangle(top_left, top_right, bottom_right, bottom_left) do
    [{left, top}, _, {bottom_right_x, bottom_right_y}, _] = quadrilateral

    # A corner is an offset from the top left, so a negative one lies
    # outside the image. Passed on to crop/5 it would be read as
    # measured from the far edge.
    if left < 0 or top < 0 do
      {:error,
       %Image.Error{
         reason: :out_of_bounds,
         operation: :crop,
         value: quadrilateral,
         message:
           "Cannot define a crop region that extends past the edge of the image. " <>
             "Found #{inspect(quadrilateral)}"
       }}
    else
      width = bottom_right_x - left + 1
      height = bottom_right_y - top + 1
      crop(image, left, top, width, height)
    end
  end

  def crop(%Vimage{} = _image, quadrilateral) do
    {:error,
     %Image.Error{
       reason: :invalid_quadrilateral,
       operation: :crop,
       value: quadrilateral,
       message: "Invalid crop bounding box. Found #{inspect(quadrilateral)}"
     }}
  end

  @doc """
  Crop an image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `quadrilateral` is a list of four 2-tuples
    representing the points of the bounding rectangle. The
    points must be ordered as `[top_left, top_right, bottom_right, bottom_left]`
    Each point is of the form `{x, y}` where `x` is the
    0-based offset from the left of the image and `y` is
    the 0-based offset from the top of the image.

  ### Returns

  * `cropped_image`, or

  * raises an exception.

  ### Note

  The bounding box must be a rectangle, not an
  arbitrary quadrilateral. If required, use `Image.warp_perspective/4`
  prior to cropping.

  ### Example

      iex> image = Image.new!(100, 50, color: :red)
      iex> cropped = Image.crop!(image, [{10, 5}, {49, 5}, {49, 34}, {10, 34}])
      iex> Image.shape(cropped)
      {40, 30, 3}

  """
  @doc subject: "Crop", since: "0.28.0"

  @spec crop!(Vimage.t(), quadrilateral()) :: Vimage.t() | no_return()
  def crop!(%Vimage{} = image, quadrilateral) do
    case crop(image, quadrilateral) do
      {:ok, cropped} -> cropped
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Crop an image returning a cropped image
  or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `left` is the left edge of the crop area as an
    integer or a float in the range `-1.0..1.0`.
    If `left` is an integer it is the absolute number
    of pixels. If `left` is a float it's a fraction of the width
    of the image. If `left` is zero or positive it is measured
    from the left edge of the image. If it's negative it places
    the right edge of the crop area that far in from the right
    edge of the image, so `-10` with a width of `20` crops the
    20 pixels that end 10 pixels from the right edge. `left` may
    also be one of `:left`, `:center` and `:right`
    indicating the crop is relative to the left, center
    or right of the image.

  * `top` is the top edge of the crop area as an
    integer or a float in the range `-1.0..1.0`.
    If `top` is an integer it is the absolute number of
    pixels. If `top` is a float it's a fraction of the height
    of the image. If `top` is zero or positive it is measured
    from the top edge of the image. If it's negative it places
    the bottom edge of the crop area that far in from the bottom
    edge of the image. `top` may
    also be one of `:top`, `:middle` and `:bottom`
    indicating the crop is relative to the top, middle
    or bottom of the image.

  * `width` is the width of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `width` is an integer it is the absolute
    number of pixels. If `width` is a float it's the fraction
    of the original image width.

  * `height` is the height of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `height` is an integer it's the absolute number
    of pixels. If `height` is a float it's the fraction
    of the original image height.

  ### Returns

  * `cropped_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(100, 50, color: :red)
      iex> cropped = Image.crop!(image, 10, 5, 40, 30)
      iex> Image.shape(cropped)
      {40, 30, 3}

  """
  @doc subject: "Crop"

  @spec crop!(
          image :: Vimage.t(),
          left :: x_location(),
          top :: y_location(),
          width :: pos_integer() | float(),
          height :: pos_integer() | float()
        ) ::
          Vimage.t() | no_return

  def crop!(%Vimage{} = image, left, top, width, height) do
    case crop(image, left, top, width, height) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Crops the center from an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `width` is the width of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `width` is an integer it is the absolute number
    of pixels. If `width` is a float it is the fraction
    of the original image width.

  * `height` is the height of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `height` is an integer it is the absolute number
    of pixels. If `height` is a float it is the fraction
    of the original image height.

  ### Notes

  * An error will be returned if `width` and `height` are
    not equal to or smaller than the `image` dimensions.

  * This function is a convenience function equivalent to
    calling `Image.crop(image, :center, :middle, width, height)`.

  * The gain map of an UltraHDR image is transformed with the image,
    so its HDR rendition stays aligned. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, cropped_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(100, 100, color: :red)
      iex> {:ok, cropped} = Image.center_crop(image, 50, 40)
      iex> Image.shape(cropped)
      {50, 40, 3}

  """
  @doc subject: "Crop", since: "0.27.0"

  @spec center_crop(image :: Vimage.t(), width :: pos_integer(), height :: pos_integer()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def center_crop(%Vimage{} = image, width, height) do
    image
    |> crop(:center, :middle, width, height)
    |> Image.Error.put_operation(:center_crop)
  end

  @doc """
  Crops the center from an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `width` is the width of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `width` is an integer it is the absolute number
    of pixels. If `width` is a float it is the fraction
    of the original image width.

  * `height` is the height of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `height` is an integer it is the absolute number
    of pixels. If `height` is a float it is the fraction
    of the original image height.

  ### Notes

  * An error will be returned if `width` and `height` are
    not equal to or smaller than the `image` dimensions.

  * This function is a convenience function equivalent to
    calling `Image.crop!(image, :center, :middle, width, height)`.

  ### Returns

  * `cropped_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(100, 100, color: :red)
      iex> cropped = Image.center_crop!(image, 50, 40)
      iex> Image.shape(cropped)
      {50, 40, 3}

  """
  @doc subject: "Crop", since: "0.27.0"

  @spec center_crop!(Vimage.t(), pos_integer(), pos_integer()) ::
          Vimage.t() | no_return()

  def center_crop!(%Vimage{} = image, crop_width, crop_height) do
    case center_crop(image, crop_width, crop_height) do
      {:ok, cropped} -> cropped
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Crops an image to the region of it most likely to draw attention,
  without resizing it.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `width` is the width of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `width` is an integer it is the absolute number
    of pixels. If `width` is a float it is the fraction
    of the original image width.

  * `height` is the height of the area remaining as a
    positive integer or a float greater than `0.0` and at
    most `1.0`. If `height` is an integer it is the absolute number
    of pixels. If `height` is a float it is the fraction
    of the original image height.

  ### Notes

  * The point of most interest is found by libvips' attention
    measure, which looks for skin tones, strong colours and detail,
    as `Image.thumbnail/3` does with `crop: :attention`. The area is
    centred on that point, and moved back into the image where it
    would run past an edge.

  * An error will be returned if `width` and `height` are
    not equal to or smaller than the `image` dimensions.

  * For an image with several pages, such as an animated GIF, the
    point is found in the first page and every page is cropped there.

  * The gain map of an UltraHDR image is transformed with the image,
    so its HDR rendition stays aligned, and the previews in the
    metadata of the image are dropped, as `Image.crop/5` does.

  ### Returns

  * `{:ok, cropped_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, cropped} = Image.smart_crop(image, 100, 80)
      iex> Image.shape(cropped)
      {100, 80, 3}

  """
  @doc subject: "Crop", since: "1.1.0"

  @spec smart_crop(
          image :: Vimage.t(),
          width :: pos_integer() | float(),
          height :: pos_integer() | float()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def smart_crop(%Vimage{} = image, width, height) do
    frame_height = crop_frame_height(image)
    dims = {width(image), frame_height}

    result =
      with {_left, _top, width, height} <- Options.Crop.normalize_box(dims, 0, 0, width, height),
           {:ok, {left, top}} <- attention_corner(image, dims, width, height) do
        crop(image, left, top, width, height)
      end

    Image.Error.put_operation(result, :smart_crop)
  end

  # libvips' `smartcrop` reports the point of most attention but not the
  # corner of the area it cuts, which is centred on the point and kept in
  # the image. The area is cut here by `crop/5`, which carries the gain map.
  defp attention_corner(image, {frame_width, frame_height}, width, height) do
    with {:ok, frame} <- Operation.extract_area(image, 0, 0, frame_width, frame_height),
         {:ok, {_cropped, point}} <- attention_point(frame, width, height) do
      left = clamp(point[:"attention-x"] - div(width, 2), frame_width - width)
      top = clamp(point[:"attention-y"] - div(height, 2), frame_height - height)
      {:ok, {left, top}}
    end
  end

  defp attention_point(frame, width, height) do
    case Operation.smartcrop(frame, width, height, interesting: :VIPS_INTERESTING_ATTENTION) do
      {:ok, _result} = success -> success
      {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :smart_crop)}
    end
  end

  defp clamp(start, largest) do
    start
    |> min(largest)
    |> max(0)
  end

  @doc """
  Crops an image to the region of it most likely to draw attention,
  without resizing it, or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `width` is the width of the area remaining, as for `smart_crop/3`.

  * `height` is the height of the area remaining, as for `smart_crop/3`.

  ### Returns

  * `cropped_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> cropped = Image.smart_crop!(image, 100, 80)
      iex> Image.shape(cropped)
      {100, 80, 3}

  """
  @doc subject: "Crop", since: "1.1.0"

  @spec smart_crop!(Vimage.t(), pos_integer() | float(), pos_integer() | float()) ::
          Vimage.t() | no_return()

  def smart_crop!(%Vimage{} = image, width, height) do
    case smart_crop(image, width, height) do
      {:ok, cropped} -> cropped
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Embeds an image in a larger image canvas, generating
  addition border pixels if required.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `width` is the width in pixels of the canvas
    image.

  * `height` is the height in pixels of the canvas
    image.

  * `options` is a keyword list of options.

  ### Options

  * `:x` is the x-offset into the canvas image
    where `image` will be embedded. The value may be
    a positive integer indicating a 0-based offset from
    the left of the canvas or a negative integer indicating
    a 1-based offset from the right side of the image.
    It may also be `:center` (the default) in which case the
    image will be centered horizontally within the canvas.

  * `:y` is the y-offset into the canvas image
    where `image` will be embedded. The value may be
    a positive integer indicating a 0-based offset from
    the top of the canvas or a negative integer indicating
    a 1-based offset from the bottom of the image.
    It may also be `:center` (the default) in which case the
    image will be centered vertically within the canvas.

  * `:background` defines the color that fills the generated border
    pixels. This can be specified as a single integer which will
    be applied to all bands, or a list of integers representing
    the color for each band. The color can also be supplied as a
    CSS color name as a string or atom (for example `:misty_rose`),
    a hex string (`#rrggbb`, or `#rrggbbaa` to include an alpha), or
    `:average` for the average color of the base image. See
    `Image.Pixel.to_pixel/2` for the full range of accepted color
    forms.

    If omitted, `libvips`' native all-zeros fill is used: a
    transparent border on images with an alpha band, black
    otherwise.

    To make the background semi-transparent (only meaningful when
    `image` has an alpha band), wrap the color as `{color, opacity: o}`,
    where `o` is an integer `0..255`, a float `0.0..1.0`, or the atom
    `:opaque` / `:transparent`. For example: `{:misty_rose, opacity: 0.5}`
    or `{:average, opacity: 128}`.

  * `:extend_mode` synthesizes the generated border from the *image
    content* instead of a `:background` color. A content mode consumes
    no color, so combining one with an explicit `:background` is
    contradictory and returns an error (a `nil` background counts as
    unset and does not conflict). The values are:

    * `:copy` means the generated pixels take the value of the
      nearest edge pixel of the base image.

    * `:repeat` means the generated pixels are tiles from the
      base image.

    * `:mirror` means the generated pixels are reflected tiles of
      the base image.

    * `:background` explicitly selects the background color fill,
      which is also the default behavior when no `:extend_mode` is
      given. The color comes from the `:background` option.

  ### Notes

  * The gain map of an UltraHDR image is embedded with the image,
    and the added border gets a gain that adds no HDR boost. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, embedded_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: [255, 0, 0])
      iex> {:ok, embedded} = Image.embed(image, 20, 20, background: [0, 0, 255])
      iex> Image.shape(embedded)
      {20, 20, 3}
      iex> Image.get_pixel(embedded, 0, 0)
      {:ok, [0, 0, 255]}

  """
  @doc subject: "Resize", since: "0.27.0"

  @spec embed(
          image :: Vimage.t(),
          width :: non_neg_integer(),
          height :: non_neg_integer(),
          options :: Options.Embed.embed_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def embed(image, width, height, options \\ [])

  def embed(%Vimage{} = image, width, height, options)
      when is_integer(width) and is_integer(height) and width > 0 and height > 0 do
    with {:ok, options} <- Options.Embed.validate_options(image, width, height, options) do
      embed_options = embed_options(options)
      area = {options.x, options.y, width, height}

      image
      |> Operation.embed(options.x, options.y, width, height, embed_options)
      |> GainMap.carry(image, &embed_gain_map(&1, &2, image, area, options.extend_mode))
    end
  end

  def embed(%Vimage{} = _image, width, height, _options) do
    invalid_argument(:embed, "canvas size", {width, height}, "two positive integers")
  end

  # The gain map is embedded at the same position and canvas size scaled to
  # its own resolution. A background fill is the gain map value for no boost,
  # so the new area shows the same on HDR and SDR displays; a content extend
  # mode extends the gain map the same way as the image.
  defp embed_gain_map(gain_map, {x_scale, y_scale}, image, {x, y, width, height}, extend_mode) do
    Operation.embed(
      gain_map,
      round(x * x_scale),
      round(y * y_scale),
      max(round(width * x_scale), 1),
      max(round(height * y_scale), 1),
      embed_gain_map_options(extend_mode, image, gain_map)
    )
  end

  defp embed_gain_map_options(:VIPS_EXTEND_BACKGROUND, image, gain_map) do
    [extend: :VIPS_EXTEND_BACKGROUND, background: GainMap.unit_gain(image, gain_map)]
  end

  defp embed_gain_map_options(extend_mode, _image, _gain_map) do
    [extend: extend_mode]
  end

  # With no :background, none is passed and libvips uses its native fill.
  defp embed_options(%{background: background, extend_mode: extend}) do
    [background: background, extend: extend]
  end

  defp embed_options(%{extend_mode: extend}) do
    [extend: extend]
  end

  @doc """
  Embeds an image in a larger image canvas, generating
  addition border pixels if required.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `width` is the width in pixels of the canvas
    image.

  * `height` is the height in pixels of the canvas
    image.

  * `options` is a keyword list of options.

  ### Options

  See `Image.embed/4`.

  ### Returns

  * `embedded_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: [255, 0, 0])
      iex> embedded = Image.embed!(image, 20, 20, background: [0, 0, 255])
      iex> Image.get_pixel(embedded, 0, 0)
      {:ok, [0, 0, 255]}

  """
  @doc subject: "Operation", since: "0.27.0"

  @spec embed!(Vimage.t(), non_neg_integer(), non_neg_integer(), Options.Embed.embed_options()) ::
          Vimage.t() | no_return

  def embed!(image, width, height, options \\ []) do
    case embed(image, width, height, options) do
      {:ok, embedded} -> embedded
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Replace one color in an image with another.

  Every pixel that matches becomes the same flat color. See
  `shift_color/2` to keep the shading of what is recolored.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  With the exception of the option `:replace_with`, the
  options for specifying the color or color range
  to be replaced are passed to `Image.chroma_mask/2`.

  * `:blend` is a boolean indicating if a the replacement
    should blend at the border of the color replacement.
    The default is `false`.

  * `:replace_with` is the replacement color.  This can be specified as
    a single integer which wil be applied to all bands, or a
    list of integers representing the color for each band. The
    color can also be supplied as a CSS color name as a string or
    atom. For example: `:misty_rose`. It can also be supplied as a
    hex string of the form `#rrggbb`. The default is `:black`.
    See also `Color.new/2` from the Color library.

  There are two strategies available for selecting the
  color or color range to be replaced: the
  thresholding strategy (default) and the color
  range strategy. They are mutually exclusive:
  combining options from both strategies, or
  supplying only one of `:greater_than` and
  `:less_than`, returns an error.

  #### Threshold strategy

  Masks colors within a threshold of a single color.

  * `:color` is an RGB color which represents the
    chroma key to be selected. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:auto` in which the average of the top left `10x10`
    pixels of the image is used.

  * `:threshold` is a positive integer to indicate the
    threshold around `:color` when calculating the mask,
    in 8-bit levels whatever the format of the image. The
    default is `20`.

  #### Color range strategy

  Masks colors falling between two bounds. Both options
  are required.

  * `:greater_than` is an RGB color which represents the lower
     end of the color range to be selected. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  * `:less_than` is an RGB color which represents the upper
     end of the color range to be selected. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: [0, 255, 0])
      iex> {:ok, replaced} = Image.replace_color(image, color: [0, 255, 0], replace_with: [255, 0, 0])
      iex> Image.get_pixel(replaced, 5, 5)
      {:ok, [255, 0, 0]}

  """
  @doc since: "0.30.0", subject: "Color"

  @spec replace_color(Vimage.t(), ChromaKey.chroma_key_options() | [{:replace_with, Pixel.t()}]) ::
          {:ok, Vimage.t()} | {:error, error()}

  def replace_color(%Vimage{} = image, options \\ []) do
    {to_color, options} = Keyword.pop(options, :replace_with, :black)
    {blend, options} = Keyword.pop(options, :blend, false)
    xres = Vix.Vips.Image.xres(image)
    yres = Vix.Vips.Image.yres(image)

    with {:ok, to_color} <-
           Image.Error.put_operation(Pixel.to_pixel(image, to_color), :replace_color),
         chroma_mask = chroma_mask(image, options),
         {:ok, chroma_mask} <- Image.Error.put_operation(chroma_mask, :replace_color),
         {:ok, inverted} <- Operation.invert(chroma_mask),
         {:ok, color} <- color_image(image, to_color, width(image), height(image)),
         {:ok, blend} <- if_then_else(inverted, color, image, blend: blend) do
      Operation.copy(blend, xres: xres, yres: yres)
    end
  end

  @doc """
  Replace one color in an image with another or
  raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  With the exception of the option `:replace_with`, the
  options for specifying the color or color range
  to be replaced are passed to `Image.chroma_mask/2`.

  * `:replace_with` is the replacement color.  This can be specified as
    a single integer which wil be applied to all bands, or a
    list of integers representing the color for each band. The
    color can also be supplied as a CSS color name as a string or
    atom. For example: `:misty_rose`. It can also be supplied as a
    hex string of the form `#rrggbb`. The default is `:black`.
    See also `Color.new/2` from the Color library.

  There are two strategies available for selecting the
  color or color range to be replaced: the
  thresholding strategy (default) and the color
  range strategy. They are mutually exclusive:
  combining options from both strategies, or
  supplying only one of `:greater_than` and
  `:less_than`, returns an error.

  #### Threshold strategy

  Masks colors within a threshold of a single color.

  * `:color` is an RGB color which represents the
    chroma key to be selected. The color can be an
    integer between `0..255`, a three-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:auto` in which the average of the top left `10x10`
    pixels of the image is used.

  * `:threshold` is a positive integer to indicate the
    threshold around `:color` when calculating the mask,
    in 8-bit levels whatever the format of the image. The
    default is `20`.

  #### Color range strategy

  Masks colors falling between two bounds. Both options
  are required.

  * `:greater_than` is an RGB color which represents the lower
     end of the color range to be selected. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  * `:less_than` is an RGB color which represents the upper
     end of the color range to be selected. The color can be an
     integer between `0..255`, a three-element list of
     integers representing an RGB color or an atom
     representing a CSS color name.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: [0, 255, 0])
      iex> replaced = Image.replace_color!(image, color: [0, 255, 0], replace_with: [255, 0, 0])
      iex> Image.get_pixel!(replaced, 5, 5)
      [255, 0, 0]

  """
  @doc since: "0.30.0", subject: "Color"

  @spec replace_color!(Vimage.t(), ChromaKey.chroma_key_options() | [{:replace_with, Pixel.t()}]) ::
          Vimage.t() | no_return()

  def replace_color!(%Vimage{} = image, options \\ []) do
    case replace_color(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Shifts one color in an image to another, keeping its shading.

  Every pixel near `:color` is moved by the difference between
  `:color` and `:replace_with`, so the light and dark parts of
  a surface stay light and dark in the new color. See
  `replace_color/2` to paint one flat color instead.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:color` is the color to shift, any `t:Image.Pixel.t/0`. It
    is required. `dominant_color/2` finds a prominent color of
    an image.

  * `:replace_with` is the color that `:color` becomes, any
    `t:Image.Pixel.t/0`. It is required.

  * `:threshold` is how far from `:color` a pixel can be and
    still change, a number in `0..1000`. It is a distance in the
    `a` and `b` of Lab, not the 8-bit levels of
    `replace_color/2`. `0` changes nothing. The default is `50`.

  ### Notes

  * Only the `a` and `b` of Lab decide whether a pixel matches, so
    every shade of `:color` does. A pixel moves less the further
    it is from `:color`, and not at all from `:threshold` on. The
    pixels that do not match are returned unchanged.

  * Every pixel of a grey image matches, because grey has the same
    `a` and `b` at any lightness. They all move by the difference
    in lightness, and the image stays grey. Convert it to `:srgb`
    first to give it a color.

  * A list of numbers is a pixel of the image if it can be one. In
    a 16-bit image `[200, 40, 40]` is almost black, where
    `"#c82828"` is the same red in every image.

  * The alpha band, the colorspace and the band format do not
    change. The opacity of a color is ignored, and `:none`,
    `:transparent` and `:opaque` are not colors here.

  ### Returns

  * `{:ok, shifted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: [200, 40, 40])
      iex> {:ok, shifted} = Image.shift_color(image, color: [200, 40, 40], replace_with: [40, 80, 200])
      iex> Image.get_pixel(shifted, 5, 5)
      {:ok, [40, 80, 200]}

  """
  @doc since: "1.1.0", subject: "Color"

  @spec shift_color(image :: Vimage.t(), options :: Options.ShiftColor.shift_color_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def shift_color(%Vimage{} = image, options) do
    with {:ok, options} <- Options.ShiftColor.validate_options(options) do
      image
      |> ShiftColor.shift(options)
      |> Image.Error.put_operation(:shift_color)
    end
  end

  def shift_color(image, _options) do
    invalid_argument(:shift_color, "image", image, "an image")
  end

  @doc """
  Shifts one color in an image to another, keeping its shading,
  or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See `shift_color/2`.

  ### Returns

  * `shifted_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: [200, 40, 40])
      iex> shifted = Image.shift_color!(image, color: [200, 40, 40], replace_with: [40, 80, 200])
      iex> Image.get_pixel!(shifted, 5, 5)
      [40, 80, 200]

  """
  @doc since: "1.1.0", subject: "Color"

  @spec shift_color!(image :: Vimage.t(), options :: Options.ShiftColor.shift_color_options()) ::
          Vimage.t() | no_return()

  def shift_color!(image, options) do
    case shift_color(image, options) do
      {:ok, shifted} -> shifted
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Trims an image to the bounding box of the non-background
  area.

  The image is median-filtered, all the row and column sums
  of the absolute difference from background are calculated
  in a single pass.

  Then the first row or column in each of the four directions
  where the sum is greater than threshold gives the bounding
  box that is used to define the crop area.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:background` is the color to be considered
    the background color. The default is automatically
    detected by averaging the pixels at the top
    left of the image. If background is set to
    `:alpha` then the image is trimmed to the size
    of the alpha mask.

  * `:threshold` is the integer threshold (or color
    similarity) that is applied when determining the
    bounds of the non-background area, in 8-bit levels
    whatever the format of the image. The default is
    `10`. The default value means only a small color
    background color range is considered.  Increasing
    the threshold value maybe required.

  ### Notes

  * The gain map of an UltraHDR image is transformed with the image,
    so its HDR rendition stays aligned. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, cropped_image}` which is the image
    cropped to the bounding box of the non-background
    area.

  * `{:error, reason}`. When the image is considered
    to be only the background color the error message
    is "Could not find anything to trim".

  ### Example

      iex> background = Image.new!(30, 30, color: :white)
      iex> square = Image.new!(10, 10, color: :red)
      iex> composed = Image.compose!(background, square, x: 10, y: 10)
      iex> {:ok, trimmed} = Image.trim(composed)
      iex> Image.shape(trimmed)
      {10, 10, 4}

  """
  @doc subject: "Resize", since: "0.23.0"

  @spec trim(image :: Vimage.t(), options :: Options.Trim.trim_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def trim(%Vimage{} = image, options \\ []) do
    case do_find_trim(image, options) do
      {:ok, {left, top, width, height}} ->
        crop(image, left, top, width, height)

      error ->
        error
    end
  end

  @doc """
  Trims an image to the bounding box of the non-background
  area or raises an exception.

  The image is median-filtered, all the row and column sums
  of the absolute difference from background are calculated
  in a single pass.

  Then the first row or column in each of the four directions
  where the sum is greater than threshold gives the bounding
  box that is used to define the crop area.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:background` is the color to be considered
    the background color. The default is automatically
    detected by averaging the pixels at the top
    left of the image. If background is set to
    `:alpha` then the image is trimmed to the size
    of the alpha mask.

  * `:threshold` is the integer threshold (or color
    similarity) that is applied when determining the
    bounds of the non-background area, in 8-bit levels
    whatever the format of the image. The default is
    `10`. The default value means only a small color
    background color range is considered.  Increasing
    the threshold value maybe required.

  ### Returns

  * `cropped_image` which is the image
    cropped to the bounding box of the non-background
    area, or

  * raises an exception.

  ### Example

      iex> background = Image.new!(30, 30, color: :white)
      iex> square = Image.new!(10, 10, color: :red)
      iex> composed = Image.compose!(background, square, x: 10, y: 10)
      iex> trimmed = Image.trim!(composed)
      iex> Image.shape(trimmed)
      {10, 10, 4}

  """
  @doc subject: "Resize", since: "0.23.0"

  @spec trim!(image :: Vimage.t(), options :: Options.Trim.trim_options()) ::
          Vimage.t() | no_return()

  def trim!(%Vimage{} = image, options \\ []) do
    case trim(image, options) do
      {:ok, trimmed} -> trimmed
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Finds the bounding box of the non-background
  area.

  The image is median-filtered, all the row and column sums
  of the absolute difference from background are calculated
  in a single pass.

  Then the first row or column in each of the four directions
  where the sum is greater than threshold gives the bounding
  box.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:background` is the color to be considered
    the background color. The default is automatically
    detected by averaging the pixels at the top
    left of the image. If background is set to
    `:alpha` then the image is trimmed to the size
    of the alpha mask.

  * `:threshold` is the integer threshold (or color
    similarity) that is applied when determining the
    bounds of the non-background area, in 8-bit levels
    whatever the format of the image. The default is
    `10`. The default value means only a small color
    background color range is considered.  Increasing
    the threshold value maybe required.

  ### Returns

  * `{:ok, {left, top, width, height}}` which is the bounding box
    of the non-background area, or

  * `{:error, reason}`.

  ### Example

      iex> square = Image.new!(10, 10, color: :white)
      iex> {:ok, image} = Image.embed(square, 40, 40, background: :black)
      iex> Image.find_trim(image)
      {:ok, {15, 15, 10, 10}}

  """
  @doc subject: "Resize", since: "0.56.0"

  @spec find_trim(image :: Vimage.t(), options :: Options.Trim.trim_options()) ::
          {:ok, bounding_box()} | {:error, error()}

  def find_trim(%Vimage{} = image, options \\ []) do
    image
    |> do_find_trim(options)
    |> Image.Error.put_operation(:find_trim)
  end

  # Shared with trim/2, whose errors name :trim.
  defp do_find_trim(image, options) do
    case Keyword.pop(options, :background) do
      {:alpha, other_options} ->
        find_trim_to_alpha(image, other_options)

      _other ->
        find_trim_to_color(image, options)
    end
  end

  defp find_trim_to_color(image, options) do
    with {:ok, options} <- Options.Trim.validate_options(image, options),
         {:ok, background} <- maybe_calculate_color(image, options.background),
         {:ok, {image, background}} <- to_8_bit_levels(image, background) do
      threshold = options.threshold

      case Operation.find_trim(image, background: background, threshold: threshold) do
        {:ok, {_left, _top, 0, 0}} ->
          {:error, nothing_to_trim_error()}

        {:ok, {left, top, width, height}} ->
          {:ok, {left, top, width, height}}

        error ->
          error
      end
    end
  end

  defp find_trim_to_alpha(%Vimage{} = image, options) do
    image
    |> split_alpha()
    |> find_trim_to_alpha(image, options)
  end

  defp find_trim_to_alpha({_other_bands, alpha}, image, options) when not is_nil(alpha) do
    # find_trim runs against the (1-band) alpha channel itself, so the
    # background must be encoded for that single-band image, not the
    # original multi-band one.
    options = Keyword.put(options, :background, :black)

    with {:ok, options} <- Options.Trim.validate_options(alpha, options),
         {:ok, alpha} <- alpha_to_8_bit_levels(alpha, image) do
      case Operation.find_trim(alpha,
             background: options.background,
             threshold: options.threshold
           ) do
        {:ok, {_left, _top, 0, 0}} ->
          {:error, nothing_to_trim_error()}

        {:ok, {left, top, width, height}} ->
          {:ok, {left, top, width, height}}

        error ->
          error
      end
    end
  end

  defp find_trim_to_alpha({_other_bands, nil}, _image, _options) do
    message = "Image has no alpha band"
    {:error, %Image.Error{reason: :no_alpha_band, operation: :trim, message: message}}
  end

  defp nothing_to_trim_error do
    message = "Could not find anything to trim"
    %Image.Error{reason: :nothing_to_trim, operation: :trim, message: message}
  end

  @doc """
  Finds the bounding box of the non-background
  area or raises an error.

  The image is median-filtered, all the row and column sums
  of the absolute difference from background are calculated
  in a single pass.

  Then the first row or column in each of the four directions
  where the sum is greater than threshold gives the bounding
  box.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:background` is the color to be considered
    the background color. The default is automatically
    detected by averaging the pixels at the top
    left of the image. If background is set to
    `:alpha` then the image is trimmed to the size
    of the alpha mask.

  * `:threshold` is the integer threshold (or color
    similarity) that is applied when determining the
    bounds of the non-background area, in 8-bit levels
    whatever the format of the image. The default is
    `10`. The default value means only a small color
    background color range is considered.  Increasing
    the threshold value maybe required.

  ### Returns

  * `{left, top, width, height}` which is the bounding box
    of the non-background area, or

  * raises an exception.

  ### Example

      iex> square = Image.new!(10, 10, color: :white)
      iex> {:ok, image} = Image.embed(square, 40, 40, background: :black)
      iex> Image.find_trim!(image)
      {15, 15, 10, 10}

  """
  @doc subject: "Resize", since: "0.56.0"

  @spec find_trim!(image :: Vimage.t(), options :: Options.Trim.trim_options()) ::
          bounding_box() | no_return()

  def find_trim!(%Vimage{} = image, options \\ []) do
    case find_trim(image, options) do
      {:ok, bounding_box} -> bounding_box
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Flatten an alpha layer out of an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:background` is the pixel used when flattening the alpha. It can
    be an integer `0..255`, a list of integers, a CSS color name as a
    string or atom, a hex string, or `:average` (the image's average
    color). If omitted, `libvips`' native all-zeros fill is used:
    black in most colorspaces, paper-white in CMYK. This matches how
    writing to a non-alpha format flattens. Pass `:black`, `:white`
    or an explicit pixel to force a specific background. Any alpha
    is ignored, the flattened background is always opaque.

  ### Returns

  * `{:ok, flattened_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(5, 5, color: [0, 255, 0, 255])
      iex> {:ok, flattened} = Image.flatten(image)
      iex> Image.has_alpha?(flattened)
      false

  """
  @doc subject: "Operation", since: "0.23.0"

  @spec flatten(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def flatten(%Vimage{} = image, options \\ []) do
    with {:ok, options} <- Image.Error.check_known_options(options, [:background], :flatten) do
      do_flatten(image, Keyword.get(options, :background))
    end
  end

  # No (or nil) `:background`: defer to libvips' native all-zeros fill
  # (black in most colorspaces, paper-white in CMYK), matching how
  # writing to a non-alpha format flattens.
  defp do_flatten(image, nil) do
    flatten_alpha(image, [])
  end

  # The background is resolved even when there is no alpha to flatten,
  # so an invalid background is an error whatever the image.
  defp do_flatten(image, background) do
    resolved = Image.BackgroundColor.resolve(image, background)

    with {:ok, resolved} <- Image.Error.put_operation(resolved, :flatten) do
      # Flatten strips alpha and replaces it with the background, so the
      # background must be the opaque color part only.
      flatten_alpha(image, background: Pixel.strip_alpha(resolved, image))
    end
  end

  defp flatten_alpha(image, options) do
    if has_alpha?(image) do
      with {:ok, image} <- readable_twice(image) do
        image
        |> Operation.flatten(options)
        |> without_transparent(image)
      end
    else
      {:ok, image}
    end
  end

  @doc """
  Flatten an alpha layer out of an image
  or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:background` is the pixel used when flattening the alpha. It can
    be an integer `0..255`, a list of integers, a CSS color name as a
    string or atom, a hex string, or `:average` (the image's average
    color). If omitted, `libvips`' native all-zeros fill is used:
    black in most colorspaces, paper-white in CMYK. This matches how
    writing to a non-alpha format flattens. Pass `:black`, `:white`
    or an explicit pixel to force a specific background. Any alpha
    is ignored, the flattened background is always opaque.

  ### Returns

  * `flattened_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(4, 4, color: [255, 0, 0, 0])
      iex> flattened = Image.flatten!(image, background: [0, 0, 255])
      iex> Image.get_pixel(flattened, 0, 0)
      {:ok, [0, 0, 255]}

  """
  @doc subject: "Operation", since: "0.23.0"

  @spec flatten!(image :: Vimage.t(), options :: Keyword.t()) :: Vimage.t() | no_return()
  def flatten!(%Vimage{} = image, options \\ []) do
    case flatten(image, options) do
      {:ok, flattened} -> flattened
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Dilate an image mask, adding a pixels to the
  edge of the mask.

  Mask is used in the sense of an image, potentially
  wuth an alpha band. The results on
  other image types is undefined.

  The added pixels are the same color as the edge
  pixels in the mask.

  ### Arguments

  * `image` is any non-complex `t:Vix.Vips.Image.t/0`.

  * `radius` is an integer in the range `#{inspect(@rank_radius_range)}`
    representing the approximate number of
    pixels to dilate. The default is `1`.

  ### Returns

  * `{:ok, dilated_mask}`, or

  * `{:error, reason}`.

  ### Notes

  * Dilate works for any non-complex image type, with any
    number of bands. The input is dilated by copying
    edge pixels before performing the operation so that
    the output image has the same size as the input.

  * Edge pixels in the output image are only
    approximate.

  * The dilation is implemented as a [rank filter](https://www.sciencedirect.com/science/article/abs/pii/S0031320301000474?via%3Dihub).

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> {:ok, dilated} = Image.dilate(image, 2)
      iex> Image.shape(dilated)
      {20, 20, 3}

  """

  # A rank filter is used since it will operate on a
  # greyscale image such as a mask.

  # The libvips morphological operators work on binary
  # images only (pixel is either black or white).

  # See also the discussions at:
  #  https://github.com/libvips/libvips/discussions/2345
  #  https://github.com/libvips/libvips/discussions/3108
  #  https://github.com/libvips/libvips/discussions/2123
  #  https://github.com/libvips/ruby-vips/issues/159

  @doc subject: "Operation", since: "0.23.0"

  @spec dilate(image :: Vimage.t(), radius :: pos_integer) ::
          {:ok, Vimage.t()} | {:error, error()}

  def dilate(image, radius \\ 1)

  def dilate(image, radius) when is_integer(radius) and radius in @rank_radius_range do
    rank(image, radius + radius * 2, &(&1 * &1 - 1))
  end

  def dilate(_image, radius) do
    invalid_argument(
      :dilate,
      "radius",
      radius,
      "an integer in #{inspect(@rank_radius_range)}"
    )
  end

  @doc """
  Dilate an image mask, adding a pixels to the
  edge of the mask or raising an exception.

  Mask is used in the sense of an image, potentially
  wuth an alpha band. The results on
  other image types is undefined.

  The added pixels are the same color as the edge
  pixels in the mask.

  ### Arguments

  * `image` is any non-complex `t:Vix.Vips.Image.t/0`.

  * `radius` is an integer in the range `#{inspect(@rank_radius_range)}`
    representing the approximate number of
    pixels to dilate. The default is `1`.

  ### Returns

  * `dilated_mask`, or

  * raises an exception.

  ### Notes

  * Dilate works for any non-complex image type, with any
    number of bands. The input is dilated by copying
    edge pixels before performing the operation so that
    the output image has the same size as the input.

  * Edge pixels in the output image are only
    approximate.

  * The dilation is implemented as a [rank filter](https://www.sciencedirect.com/science/article/abs/pii/S0031320301000474?via%3Dihub).

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> dilated = Image.dilate!(image, 2)
      iex> Image.shape(dilated)
      {20, 20, 3}

  """
  @doc subject: "Operation", since: "0.23.0"

  @spec dilate!(image :: Vimage.t(), radius :: pos_integer) :: Vimage.t() | no_return()
  def dilate!(%Vimage{} = image, radius \\ 1) do
    case dilate(image, radius) do
      {:ok, dilated} -> dilated
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Erode an image mask, removing pixels from the
  edge of the mask.

  Mask is used in the sense of an image, potentially
  with an alpha band. The results on
  other image types is undefined.

  ### Arguments

  * `image` is any non-complex-number `t:Vix.Vips.Image.t/0`.

  * `radius` is an integer in the range `#{inspect(@rank_radius_range)}`
    representing the approximate number of
    pixels to erode. The default is `1`.

  ### Returns

  * `{:ok, eroded_mask}`, or

  * `{:error, reason}`.

  ### Notes

  * Erode works for any non-complex-number image type with any
    number of bands. The input is eroded by copying
    edge pixels before performing the operation so that
    the output image has the same size as the input.

  * Edge pixels in the output image are only
    approximate.

  * The erosion is implemented as a [rank filter](https://www.sciencedirect.com/science/article/abs/pii/S0031320301000474?via%3Dihub).

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> {:ok, eroded} = Image.erode(image, 2)
      iex> Image.shape(eroded)
      {20, 20, 3}

  """
  @doc subject: "Operation", since: "0.23.0"

  @spec erode(image :: Vimage.t(), radius :: pos_integer()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def erode(image, radius \\ 1)

  def erode(image, radius) when is_integer(radius) and radius in @rank_radius_range do
    rank(image, radius + radius * 2, fn _size -> 0 end)
  end

  def erode(_image, radius) do
    invalid_argument(
      :erode,
      "radius",
      radius,
      "an integer in #{inspect(@rank_radius_range)}"
    )
  end

  @doc """
  Erode an image mask, removing pixels from the
  edge of the mask or raising an exception.

  Mask is used in the sense of an image, potentially
  with an alpha band. The results on
  other image types is undefined.

  ### Arguments

  * `image` is any non-complex-number `t:Vix.Vips.Image.t/0`.

  * `radius` is an integer in the range `#{inspect(@rank_radius_range)}`
    representing the approximate number of
    pixels to erode. The default is `1`.

  ### Returns

  * `eroded_mask`, or

  * raises an exception.

  ### Notes

  * Erode works for any non-complex-number image type with any
    number of bands. The input is eroded by copying
    edge pixels before performing the operation so that
    the output image has the same size as the input.

  * Edge pixels in the output image are only
    approximate.

  * The erosion is implemented as a [rank filter](https://www.sciencedirect.com/science/article/abs/pii/S0031320301000474?via%3Dihub).

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> eroded = Image.erode!(image, 2)
      iex> Image.shape(eroded)
      {20, 20, 3}

  """
  @doc subject: "Operation", since: "0.23.0"

  @spec erode!(image :: Vimage.t(), radius :: pos_integer()) :: Vimage.t() | no_return()
  def erode!(%Vimage{} = image, radius \\ 1) do
    case erode(image, radius) do
      {:ok, eroded} -> eroded
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Rotate an image clockwise (to the
  right) by a number of degrees.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `angle` is a `float` number of degrees
    to rotate in a clockwise direction.

  * `options` is a keyword list of options.

  ### Options

  * `:idx`, `:idy`, `:odx` and `:ody` displace the image relative to
    the rotation. See the *Displacements* section below.

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear` (the default), `:bicubic`,
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Rotate.interpolate/0` for more information
    about the available options. This option has no effect for
    discrete rotations (see below) which copy source pixels
    directly.

  * `:background` defines the color used to fill the blank areas
    of the canvas exposed by the rotation. This can be specified as
    a single integer which will be applied to all bands, or a list
    of integers representing the color for each band (including an
    optional alpha band). The color can also be supplied as a CSS
    color name as a string or atom. For example: `:misty_rose`.
    It can also be supplied as a hex string of the form `#rrggbb`.
    Can also be set to `:average` in which case the background will
    be the average color of the base image.

    If omitted, `libvips`' native all-zeros fill is used:
    transparent for images with an alpha band, black otherwise.

    See `Image.Pixel.to_pixel/2` for the full range of accepted
    color forms.

  ## Transparent backgrounds

  A partially transparent `:background` is reproduced exactly. The one
  exception is a *fully* transparent fill (`opacity: 0`) with non-zero
  color bands: color cannot be recovered from under zero alpha, so it
  is rendered as transparent black rather than the declared color.

  ## Discrete rotation

  When `angle` is a multiple of 90, and all displacement options
  are unset, `nil`, `0` or `0.0`, the rotation will be done as a
  discrete operation in order to preserve source pixel values.

  ## Displacements

  * `:idx` and `:idy` are the horizontal and vertical *input*-space
    displacements (default `0.0`). Applied before the rotation, so the
    shift is itself rotated.

  * `:odx` and `:ody` are the horizontal and vertical *output*-space
    displacements (default `0.0`). Applied after the rotation.

  ### Notes

  * The gain map of an UltraHDR image is rotated with the image, and
    the corners an angle that is not a multiple of 90° exposes get the
    gain that adds no HDR boost. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  * An animation opened with `pages: :all` is rotated as one tall
    image, which breaks or reverses it. Use `map_join_pages/2` to
    rotate each page.

  ### Returns

  * `{:ok, rotated_image}`, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.new!(20, 10, color: :blue)
      iex> {:ok, rotated} = Image.rotate(image, 90)
      iex> Image.shape(rotated)
      {10, 20, 3}

  A partially transparent `:background` fills the exposed canvas exactly:

      iex> image = Image.new!(20, 20, color: [255, 0, 0, 255])
      iex> {:ok, rotated} = Image.rotate(image, 45, background: [10, 20, 30, 40])
      iex> Image.get_pixel!(rotated, 1, 1)
      [10, 20, 30, 40]

  """
  @doc subject: "Operation"

  @spec rotate(
          image :: Vimage.t(),
          angle :: float(),
          options :: Options.Rotate.rotation_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def rotate(image, angle, options \\ [])

  def rotate(%Vimage{} = image, angle, options) when is_number(angle) do
    with {:ok, options} <- Options.Rotate.validate_options(image, options) do
      rot_angle = rot_angle(angle, options)

      # Every branch carries the gain map: `vips_rotate` is the affine
      # transform by the rotation matrix, so the gain map is rotated with it.
      cond do
        rot_angle ->
          image
          |> Operation.rot(rot_angle)
          |> GainMap.carry(image, fn gain_map, _scale -> Operation.rot(gain_map, rot_angle) end)

        has_alpha?(image) ->
          # `vips_rotate` doesn't expose the `:premultiplied` option, so alpha
          # images run the equivalent affine, which premultiplies explicitly
          # when the `:background` requires it.
          # Rotate has no `:extend_mode`, so set the fringe extend explicitly.
          options = Keyword.put(options, :extend, :VIPS_EXTEND_BACKGROUND)
          affine_transform(image, rotation_matrix(angle), options)

        true ->
          image
          |> Operation.rotate(angle, options)
          |> carry_affine_gain_map(image, rotation_matrix(angle), options)
      end
    end
  end

  def rotate(%Vimage{} = _image, angle, _options) do
    invalid_argument(:rotate, "angle", angle, "a number of degrees")
  end

  defp rotation_matrix(angle) do
    radians = angle * :math.pi() / 180.0
    [:math.cos(radians), -:math.sin(radians), :math.sin(radians), :math.cos(radians)]
  end

  defp rot_angle(angle, options) do
    if Options.Rotate.no_displacement?(options) do
      to_rot_angle(angle)
    end
  end

  defp to_rot_angle(angle) when is_integer(angle) and rem(angle, 90) == 0 do
    angle
    |> Integer.mod(360)
    |> rot_angle_from_degrees()
  end

  defp to_rot_angle(angle) when is_float(angle) and angle == trunc(angle) do
    angle
    |> trunc()
    |> to_rot_angle()
  end

  defp to_rot_angle(_angle) do
    nil
  end

  defp rot_angle_from_degrees(0) do
    :VIPS_ANGLE_D0
  end

  defp rot_angle_from_degrees(90) do
    :VIPS_ANGLE_D90
  end

  defp rot_angle_from_degrees(180) do
    :VIPS_ANGLE_D180
  end

  defp rot_angle_from_degrees(270) do
    :VIPS_ANGLE_D270
  end

  @doc """
  Rotate an image clockwise (to the
  right) by a number of degrees.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `angle` is a `float` number of degrees
    to rotate in a clockwise direction.

  * `options` is a keyword list of options.
    See `Image.rotate/3`.

  ## Displacements

  The `:idx`, `:idy`, `:odx` and `:ody` displacement options behave
  as documented for `Image.rotate/3`.

  ### Notes

  * An animation opened with `pages: :all` is rotated as one tall
    image, which breaks or reverses it. Use `map_join_pages/2` to
    rotate each page.

  ### Returns

  * `rotated_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 10, color: :blue)
      iex> rotated = Image.rotate!(image, 180)
      iex> Image.shape(rotated)
      {20, 10, 3}

  """
  @doc subject: "Operation"

  @spec rotate!(
          image :: Vimage.t(),
          angle :: float(),
          options :: Options.Rotate.rotation_options()
        ) ::
          Vimage.t() | no_return()

  def rotate!(%Vimage{} = image, angle, options \\ []) do
    case rotate(image, angle, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Rotate an image based upon the orientation
  information in an image's EXIF data.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Notes

  * The gain map of an UltraHDR image is transformed with the image,
    so its HDR rendition stays aligned. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, {auto_rotated_image, flags}}`, or

  * `{:error, reason}`.

  ### Flags

  A two-entry `t:Keyword.t/0` is returned indicating what actions
  were taken:

  * `:flip` which is a boolean indicating if the image
    was flipped or not.

  * `:angle` through which the image was rotated.
    This value will be one of `0`, `90`, `180` or
    `270` representing the degrees of rotation.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, {_autorotated, flags}} = Image.autorotate(image)
      iex> flags
      %{flip: false, angle: 0}

  """
  @doc subject: "Operation"

  @spec autorotate(image :: Vimage.t()) ::
          {:ok, {Vimage.t(), map()}} | {:error, error()}

  def autorotate(%Vimage{} = image) do
    case Operation.autorot(image) do
      {:ok, {rotated, flags}} ->
        autorotate_result(rotated, image, flags)

      other ->
        other
    end
  end

  defp autorotate_result(rotated, image, flags) do
    case GainMap.carry({:ok, rotated}, image, &autorotate_gain_map(&1, &2, image)) do
      {:ok, rotated} -> {:ok, {rotated, decode_rotation_flags(flags)}}
      error -> error
    end
  end

  # The gain map is given the source image's orientation and rotated by
  # `autorot` as well, so it gets exactly the same rotation and flip.
  defp autorotate_gain_map(gain_map, _scale, image) do
    case VipsImage.header_value(image, "orientation") do
      {:ok, orientation} -> orient_gain_map(gain_map, orientation)
      {:error, _reason} -> {:ok, gain_map}
    end
  end

  defp orient_gain_map(gain_map, orientation) do
    set_orientation = &VipsMutableImage.set(&1, "orientation", :gint, orientation)

    with {:ok, oriented} <- VipsImage.mutate(gain_map, set_orientation),
         {:ok, {rotated, _flags}} <- Operation.autorot(oriented) do
      {:ok, rotated}
    end
  end

  defp decode_rotation_flags(flags) do
    angle = Map.fetch!(flags, :angle)
    angle = Map.fetch!(@rotation_encoding, angle)

    Map.put(flags, :angle, angle)
  end

  @doc """
  Rotate an image based upon the orientation
  information in an image's EXIF data. Returns
  a potentially rotated image or raises and
  exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `auto_rotated_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> autorotated = Image.autorotate!(image)
      iex> Image.shape(autorotated)
      {300, 328, 3}

  """
  @doc subject: "Operation"

  @spec autorotate!(image :: Vimage.t()) ::
          Vimage.t() | no_return()

  def autorotate!(image) do
    case autorotate(image) do
      {:ok, {image, _flags}} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Overrides an image's EXIF orientation tag without rotating
  the underlying pixel data.

  EXIF orientation is a 1–8 enum that tells viewers how to
  display the stored pixels (1 = no transform, 3 = rotate 180°,
  6 = rotate 90° clockwise, 8 = rotate 90° counter-clockwise,
  even values mirror as well). `set_orientation/2` rewrites
  this metadata field in place. Combine with `Image.open/2`'s
  default `autorotate: false` to keep the image orientation
  under your control across the load → process → write
  pipeline.

  Imgix's `or=<n>` and similar CDN parameters use this to let
  callers ignore or override the orientation a camera burned
  into a JPEG.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `orientation` is an integer in `1..8`. See the [EXIF
    orientation reference](https://magnushoff.com/articles/jpeg-orientation/)
    for the visual meaning of each value.

  ### Returns

  * `{:ok, image_with_orientation}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> {:ok, rotated_metadata} = Image.set_orientation(image, 6)
      iex> Vix.Vips.Image.header_value(rotated_metadata, "orientation")
      {:ok, 6}

  """
  @doc since: "0.67.0"
  @doc subject: "Metadata"

  @spec set_orientation(image :: Vimage.t(), orientation :: integer()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def set_orientation(%Vimage{} = image, orientation)
      when is_integer(orientation) and orientation in 1..8 do
    VipsImage.mutate(image, fn mut_img ->
      VipsMutableImage.set(mut_img, "orientation", :gint, orientation)
    end)
  end

  def set_orientation(%Vimage{} = _image, orientation) do
    invalid_argument(
      :set_orientation,
      "orientation",
      orientation,
      "an integer in 1..8"
    )
  end

  @doc """
  Overrides an image's EXIF orientation tag, or raises on
  error.

  See `set_orientation/2` for argument documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `orientation` is the EXIF orientation as an integer from `1` to `8`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> rotated_metadata = Image.set_orientation!(image, 6)
      iex> Vix.Vips.Image.header_value(rotated_metadata, "orientation")
      {:ok, 6}

  """
  @doc since: "0.67.0"
  @doc subject: "Metadata"

  @spec set_orientation!(image :: Vimage.t(), orientation :: integer()) :: Vimage.t() | no_return()
  def set_orientation!(%Vimage{} = image, orientation) do
    case set_orientation(image, orientation) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Adds a concentric ripple effect to an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear` (the default), `:bicubic`,
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Mapim.interpolate/0` for more information
    about the available options.

  * `:background` defines the color of pixels whose mapped coordinates
    fall outside the source image. This can be specified as a single
    integer applied to all bands, or a list of integers representing
    the color for each band. The color can also be supplied as a CSS
    color name as a string or atom (for example `:misty_rose`), a hex
    string, or `:average`. Wrap it as `{color, opacity: o}` for a
    transparent or semi-transparent fill. See
    `Image.Pixel.to_pixel/2` for the full range of accepted color
    forms.

    If omitted, `libvips`' native all-zeros fill is used: transparent
    for images with an alpha band, black otherwise.

  ## Transparent backgrounds

  An alpha band passes through the transformation. A partially
  transparent `:background` is reproduced exactly. The one exception
  is a *fully* transparent fill (`opacity: 0`) with non-zero color bands:
  color cannot be recovered from under zero alpha, so it is rendered as
  transparent black rather than the declared color.

  ### Notes

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, image_with_ripple}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 10, color: :blue)
      iex> {:ok, rippled} = Image.ripple(image)
      iex> Image.shape(rippled)
      {20, 10, 3}

  """
  @doc subject: "Operation"

  @spec ripple(Vimage.t(), Options.Mapim.background_options()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def ripple(%Vimage{} = image, options \\ []) do
    use Image.Math

    width = width(image)
    height = height(image)

    # The index image has pixel (0, 0) at the top left with value [0, 0], and
    # pixel (width, height) at the bottom right with value [width, height].
    # Centred on (0, 0) and converted to polar space, each pixel is a distance
    # and an angle in degrees. The sine of the distance scaled by 1/distance
    # makes the ripple, and converting back to rectangular coordinates gives
    # vectors that displace the original index image.
    validated = Options.Mapim.validate_options(image, options, [:interpolate, :background])

    with {:ok, options} <- Image.Error.put_operation(validated, :ripple),
         {:ok, index} <- Operation.xyz(width, height),
         {:ok, polar} <- Complex.polar(index - [width / 2, height / 2]),
         ripple = 10_000 * sin!(polar[0] * 3) / (1 + polar[0]),
         {:ok, joined} <- Operation.bandjoin([ripple, polar[1]]),
         {:ok, rectangular} <- Complex.rectangular(joined) do
      mapim(image, index + rectangular, options)
    end
  end

  @doc """
  Adds a concentric ripple effect to an image
  returning an image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See `Image.ripple/2`.

  ### Returns

  * `image_with_ripple`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 10, color: :blue)
      iex> rippled = Image.ripple!(image)
      iex> Image.shape(rippled)
      {20, 10, 3}

  """
  @doc subject: "Operation"

  @spec ripple!(Vimage.t(), Options.Mapim.background_options()) :: Vimage.t() | no_return()
  def ripple!(%Vimage{} = image, options \\ []) do
    case ripple(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Apply a circular mask to an image.

  The returned image has an alpha
  band masking the circular image.

  As a result, it is best saved to a
  format, like `.png` that supports
  alpha transparency.

  Note that `.jpg` files do not support
  alpha transparency.

  An existing alpha band is scaled by the mask, so the image's
  own transparency and the circle's antialiased edge are both
  kept. The mask is computed rather than drawn as SVG, so it
  works where libvips' SVG loader is unavailable or blocked.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * There are currently no options.

  ### Returns

  * `{:ok, circular_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 10, color: :blue)
      iex> {:ok, circular} = Image.circle(image)
      iex> Image.shape(circular)
      {10, 10, 4}

  """
  @doc subject: "Mask"

  @spec circle(Vimage.t(), Keyword.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def circle(%Vimage{} = image, _options \\ []) do
    width = width(image)
    height = height(image)
    size = min(width, height)

    # A non-square image is center-cropped to a square so that the
    # mask and the image have the same dimensions.
    with {:ok, image} <- crop(image, :center, :middle, size, size),
         {:ok, mask} <- mask(:circle, size, size) do
      apply_shape_mask(image, mask)
    end
  end

  @doc """
  Apply a circular mask to an image
  returning an image or raising an
  exception.

  The returned image has an alpha
  band masking the circular image.

  As a result, it is best saved to a
  format, like `.png` that supports
  alpha transparency.

  Note that `.jpg` files do not support
  alpha transparency.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `circular_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 10, color: :blue)
      iex> circular = Image.circle!(image)
      iex> Image.has_alpha?(circular)
      true

  """
  @doc subject: "Mask"

  @spec circle!(Vimage.t(), Keyword.t()) :: Vimage.t() | no_return()
  def circle!(%Vimage{} = image, options \\ []) do
    case circle(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Apply rounded corners to an image.

  An existing alpha band is scaled by the mask, so the image's
  own transparency and the corners' antialiased edges are both
  kept. The mask is computed rather than drawn as SVG, so it
  works where libvips' SVG loader is unavailable or blocked.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:radius` is the desired corner radius in pixels, a
    non-negative number. A radius larger than half the shorter
    side is reduced to it. It may also be a `{x_radius, y_radius}`
    tuple of non-negative numbers, for elliptical corners: each is
    reduced to half its own side, so `{r, r}` keeps round corners
    on the shorter side and stretches them along the longer one
    once `r` is more than half the shorter side. The default is
    #{@default_round_corner_radius}.

  ### Returns

  * `{:ok, rounded_corner_image}`, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.new!(30, 20, color: :red)
      iex> {:ok, rounded} = Image.rounded(image)
      iex> Image.shape(rounded)
      {30, 20, 4}
      iex> Image.has_alpha?(rounded)
      true

      iex> image = Image.new!(30, 20, color: :red)
      iex> {:ok, rounded} = Image.rounded(image, radius: {15, 6})
      iex> Image.shape(rounded)
      {30, 20, 4}

  """
  @doc subject: "Mask"

  @spec rounded(Vimage.t(), Keyword.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def rounded(%Vimage{} = image, options \\ []) do
    options = Keyword.put_new(options, :radius, @default_round_corner_radius)

    with {:ok, mask} <- mask(:rounded_corners, width(image), height(image), options) do
      apply_shape_mask(image, mask)
    end
  end

  @doc """
  Apply rounded corners to an image. Returns
  an image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:radius` is the desired corner radius, a non-negative
    number or a `{x_radius, y_radius}` tuple of them, as for
    `rounded/2`. The default is #{@default_round_corner_radius}.

  ### Returns

  * `rounded_corner_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(30, 20, color: :red)
      iex> rounded = Image.rounded!(image, radius: 5)
      iex> Image.has_alpha?(rounded)
      true

  """
  @doc subject: "Mask"

  @spec rounded!(Vimage.t(), Keyword.t()) :: Vimage.t() | no_return()
  def rounded!(%Vimage{} = image, options \\ []) do
    case rounded(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Apply a squircle mask to an image.

  Each corner is a quadrant of a superellipse,
  `|x|ⁿ + |y|ⁿ = 1`, scaled to the corner radius, and the corners
  are joined by straight edges. This is the flat-sided superellipse
  that [Squircles](https://linebender.org/wiki/curves/squircle/)
  recommends: the straight edges let one corner shape fit any
  aspect ratio, and a superellipse with an exponent above `2` joins
  the edge with zero curvature, so there is no visible kink where
  the curve starts. The defaults, a radius of
  #{@default_squircle_radius_percent}% of the shorter side and
  an exponent of #{@default_squircle_exponent}, are the article's
  closest match to the Apple icon shape, equivalent to the CSS
  `border-radius: 46.2%; corner-shape: superellipse(1.585)`.

  The curve is computed exactly rather than approximated with
  Bézier curves, and the mask is anti-aliased. Because the default
  radius is proportional to the image, the shape is the same at
  every size. The mask is computed rather than drawn as SVG, so it
  works where libvips' SVG loader is unavailable or blocked.

  An existing alpha band is scaled by the mask, so the image's own
  transparency and the curve's antialiased edge are both kept.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:radius` is the corner radius in pixels: how far from each
    corner the curve meets the straight edge. A radius larger than
    half the shorter side is reduced to it, which leaves no straight
    edge on that side. The default is #{@default_squircle_radius_percent}% of the
    shorter side.

  * `:exponent` is the superellipse exponent of each corner, a
    positive number. `2` gives a circular arc, the same corner as
    `Image.rounded/2`; larger values give a squarer corner that
    curves more gradually, and values below `2` cut the corner more
    sharply. The default is #{@default_squircle_exponent}.

  ### Returns

  * `{:ok, squircle_image}`, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.new!(30, 30, color: :red)
      iex> {:ok, squircled} = Image.squircle(image)
      iex> Image.has_alpha?(squircled)
      true

      iex> image = Image.new!(120, 60, color: :red)
      iex> {:ok, squircled} = Image.squircle(image, radius: 20, exponent: 4)
      iex> Image.shape(squircled)
      {120, 60, 4}

  """
  @doc subject: "Mask"

  @spec squircle(Vimage.t(), Keyword.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def squircle(%Vimage{} = image, options \\ []) do
    with {:ok, mask} <- mask(:squircle, width(image), height(image), options) do
      apply_shape_mask(image, mask)
    end
  end

  @doc """
  Apply a squircle mask to an image. Returns
  an image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:radius` is the corner radius in pixels: how far from each
    corner the curve meets the straight edge. A radius larger than
    half the shorter side is reduced to it, which leaves no straight
    edge on that side. The default is #{@default_squircle_radius_percent}% of the
    shorter side.

  * `:exponent` is the superellipse exponent of each corner, a
    positive number. `2` gives a circular arc, the same corner as
    `Image.rounded/2`; larger values give a squarer corner that
    curves more gradually, and values below `2` cut the corner more
    sharply. The default is #{@default_squircle_exponent}.

  ### Returns

  * `squircle_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(30, 30, color: :red)
      iex> squircled = Image.squircle!(image)
      iex> Image.has_alpha?(squircled)
      true

  """
  @doc subject: "Mask"

  @spec squircle!(Vimage.t(), Keyword.t()) :: Vimage.t() | no_return()
  def squircle!(%Vimage{} = image, options \\ []) do
    case squircle(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # Applies an 8-bit shape mask as the image's alpha. An existing alpha is
  # scaled by the mask, so the shape's antialiased edge is kept and so is the
  # image's own transparency, in the alpha's own format.
  defp apply_shape_mask(image, mask) do
    case split_alpha(image) do
      {base_image, nil} ->
        with {:ok, alpha} <- mask_to_alpha(mask, base_image) do
          Operation.bandjoin([base_image, alpha])
        end

      {base_image, alpha} ->
        with {:ok, product} <- Math.multiply(alpha, mask),
             {:ok, scaled} <- Operation.linear(product, [1 / 255], [rounding(alpha)]),
             {:ok, alpha} <- Operation.cast(scaled, Vimage.format(alpha)) do
          Operation.bandjoin([base_image, alpha])
        end
    end
  end

  # An 8-bit mask as the alpha band of `image`, whose opaque value is 65535 in
  # a 16-bit image and 1.0 in a linear one. An image of no known colorspace
  # takes the mask as it is.
  defp mask_to_alpha(mask, image) do
    case Pixel.alpha_for(image, :opaque) do
      {:ok, opaque} when opaque != 255 ->
        with {:ok, scaled} <- Operation.linear(mask, [opaque / 255], [0.0]) do
          Operation.cast(scaled, Vimage.format(image))
        end

      _other ->
        {:ok, mask}
    end
  end

  # What to add before a cast, which truncates, to round to the image's format.
  defp rounding(image) do
    if Vimage.format(image) in [:VIPS_FORMAT_FLOAT, :VIPS_FORMAT_DOUBLE] do
      0.0
    else
      0.5
    end
  end

  # Create an image mask (alpha transparency) that can
  # then be applied to an image.

  # At some point this will become a public API.

  defp mask(type, width, height, options \\ [])

  defp mask(:circle, diameter, diameter, _options) do
    shape_mask(diameter, diameter, diameter / 2, 2)
  end

  defp mask(:rounded_corners, width, height, options) do
    radius = Keyword.get(options, :radius, @default_round_corner_radius)

    case corner_radii(radius, width, height) do
      {:ok, {x_radius, y_radius}} when x_radius == y_radius ->
        shape_mask(width, height, x_radius, 2)

      {:ok, {x_radius, y_radius}} ->
        elliptical_mask(width, height, x_radius, y_radius)

      {:error, _reason} = error ->
        error
    end
  end

  defp mask(:squircle, width, height, options) do
    shorter = min(width, height)
    default_radius = @default_squircle_radius_percent / 100 * shorter
    radius = Keyword.get(options, :radius, default_radius)
    exponent = Keyword.get(options, :exponent, @default_squircle_exponent)

    with {:ok, radius} <- corner_radius(radius, shorter, :squircle),
         {:ok, exponent} <- squircle_exponent(exponent) do
      shape_mask(width, height, radius, exponent)
    end
  end

  # A radius larger than half the shorter side would make the corners
  # overlap, so it is reduced to that.
  defp corner_radius(radius, shorter, _operation) when is_number(radius) and radius >= 0 do
    {:ok, min(radius, shorter / 2)}
  end

  defp corner_radius(radius, _shorter, operation) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: operation,
       value: {:radius, radius},
       message: ":radius must be a non-negative number. Found #{inspect(radius)}"
     }}
  end

  # Each radius of an elliptical corner is reduced to half its own
  # side. A corner with no width or no height is square.
  defp corner_radii({x_radius, y_radius}, width, height)
       when is_number(x_radius) and x_radius >= 0 and is_number(y_radius) and y_radius >= 0 do
    if x_radius == 0 or y_radius == 0 do
      {:ok, {0, 0}}
    else
      {:ok, {min(x_radius, width / 2), min(y_radius, height / 2)}}
    end
  end

  defp corner_radii(radius, width, height) when is_number(radius) do
    with {:ok, radius} <- corner_radius(radius, min(width, height), :rounded) do
      {:ok, {radius, radius}}
    end
  end

  defp corner_radii(radius, _width, _height) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :rounded,
       value: {:radius, radius},
       message:
         ":radius must be a non-negative number or a {x_radius, y_radius} tuple of them. " <>
           "Found #{inspect(radius)}"
     }}
  end

  defp squircle_exponent(exponent) when is_number(exponent) and exponent > 0 do
    {:ok, exponent}
  end

  defp squircle_exponent(exponent) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :squircle,
       value: {:exponent, exponent},
       message: ":exponent must be a positive number. Found #{inspect(exponent)}"
     }}
  end

  # The coverage of a rectangle whose corners are quadrants of the
  # superellipse |x|^n + |y|^n = r^n, antialiased over about a pixel.
  # Each pixel's value comes from the signed distance from its centre
  # to the edge, measured in the Lp norm for p = n: exact for a circle
  # and rounded corners (n = 2), close for a squircle. The mask is
  # computed with arithmetic rather than drawn as SVG so that it works
  # where SVG loading is unavailable or disabled, and it uses only
  # operations every supported libvips has.
  defp shape_mask(width, height, radius, exponent) do
    with {:ok, xyz} <- Operation.xyz(width, height),
         {:ok, x} <- Operation.extract_band(xyz, 0),
         {:ok, y} <- Operation.extract_band(xyz, 1),
         {:ok, offset_x} <- edge_offset(x, width, radius),
         {:ok, offset_y} <- edge_offset(y, height, radius),
         {:ok, outside} <- corner_distance(offset_x, offset_y, exponent),
         {:ok, inside} <- edge_distance(offset_x, offset_y),
         {:ok, distance} <- Math.add(outside, inside),
         {:ok, coverage} <- Operation.linear(distance, [-255.0], [255.0 * (radius + 0.5)]) do
      Operation.cast(coverage, :VIPS_FORMAT_UCHAR)
    end
  end

  # Rounded corners whose quadrants are ellipses with radii x_radius
  # and y_radius. In and near a corner the signed distance to the edge
  # is the ellipse's implicit function divided by the length of its
  # gradient: exact on the axes and for a circle, and within a small
  # fraction of a pixel near the curve, which is all the antialiasing
  # needs. Beside a corner it is the distance to the straight edge, and
  # between the corners the distance to the nearer edge.
  defp elliptical_mask(width, height, x_radius, y_radius) do
    with {:ok, xyz} <- Operation.xyz(width, height),
         {:ok, x} <- Operation.extract_band(xyz, 0),
         {:ok, y} <- Operation.extract_band(xyz, 1),
         {:ok, offset_x} <- edge_offset(x, width, x_radius),
         {:ok, offset_y} <- edge_offset(y, height, y_radius),
         {:ok, corner} <- ellipse_distance(offset_x, offset_y, x_radius, y_radius),
         {:ok, inside} <- inside_distance(offset_x, offset_y, x_radius, y_radius),
         {:ok, near_corner} <- either_positive(offset_x, offset_y),
         {:ok, distance} <- Operation.ifthenelse(near_corner, corner, inside),
         {:ok, coverage} <- Operation.linear(distance, [-255.0], [127.5]) do
      Operation.cast(coverage, :VIPS_FORMAT_UCHAR)
    end
  end

  # With p the offset beyond the straight edges, k0 = |p / r| and
  # k1 = |p / r²|, the distance is k0 (k0 - 1) / k1.
  defp ellipse_distance(offset_x, offset_y, x_radius, y_radius) do
    with {:ok, x} <- positive_part(offset_x),
         {:ok, y} <- positive_part(offset_y),
         {:ok, k0} <- scaled_length(x, y, 1 / x_radius, 1 / y_radius),
         {:ok, k1} <- scaled_length(x, y, 1 / (x_radius * x_radius), 1 / (y_radius * y_radius)),
         {:ok, k0_less_one} <- Operation.linear(k0, [1.0], [-1.0]),
         {:ok, product} <- Math.multiply(k0, k0_less_one) do
      Math.divide(product, k1)
    end
  end

  # The length of the vector (x * x_scale, y * y_scale).
  defp scaled_length(x, y, x_scale, y_scale) do
    with {:ok, x} <- Operation.linear(x, [x_scale], [0.0]),
         {:ok, y} <- Operation.linear(y, [y_scale], [0.0]),
         {:ok, x} <- Math.multiply(x, x),
         {:ok, y} <- Math.multiply(y, y),
         {:ok, sum} <- Math.add(x, y) do
      Math.pow(sum, 0.5)
    end
  end

  # Between the corners, the distance to the nearer edge as a negative
  # number.
  defp inside_distance(offset_x, offset_y, x_radius, y_radius) do
    with {:ok, x} <- Operation.linear(offset_x, [1.0], [-x_radius]),
         {:ok, y} <- Operation.linear(offset_y, [1.0], [-y_radius]),
         {:ok, larger_x?} <- Operation.relational(x, y, :VIPS_OPERATION_RELATIONAL_MORE) do
      Operation.ifthenelse(larger_x?, x, y)
    end
  end

  # Where either offset is positive: in a corner or beside one.
  defp either_positive(offset_x, offset_y) do
    with {:ok, larger} <- Operation.relational(offset_x, offset_y, :VIPS_OPERATION_RELATIONAL_MORE),
         {:ok, larger} <- Operation.ifthenelse(larger, offset_x, offset_y) do
      Operation.relational_const(larger, :VIPS_OPERATION_RELATIONAL_MORE, [0.0])
    end
  end

  # How far a pixel centre lies beyond the straight part of the edges
  # along one axis: negative between the corners, positive in them.
  defp edge_offset(coordinate, length, radius) do
    with {:ok, centred} <- Operation.linear(coordinate, [1.0], [-(length - 1) / 2]),
         {:ok, distance} <- Operation.abs(centred) do
      Operation.linear(distance, [1.0], [radius - length / 2])
    end
  end

  # In a corner, the distance from the corner's centre; zero elsewhere.
  defp corner_distance(offset_x, offset_y, exponent) do
    with {:ok, x} <- positive_part(offset_x),
         {:ok, y} <- positive_part(offset_y),
         {:ok, x} <- Math.pow(x, exponent),
         {:ok, y} <- Math.pow(y, exponent),
         {:ok, sum} <- Math.add(x, y) do
      Math.pow(sum, 1 / exponent)
    end
  end

  # Between the corners, the distance to the nearer straight edge as a
  # negative number; zero elsewhere.
  defp edge_distance(offset_x, offset_y) do
    with {:ok, difference} <- Math.subtract(offset_y, offset_x),
         {:ok, excess} <- positive_part(difference),
         {:ok, larger} <- Math.add(offset_x, excess),
         {:ok, positive} <- positive_part(larger) do
      Math.subtract(larger, positive)
    end
  end

  # The image where it is positive and zero where it is not.
  defp positive_part(image) do
    with {:ok, positive} <-
           Operation.relational_const(image, :VIPS_OPERATION_RELATIONAL_MORE, [0.0]),
         {:ok, unit} <- Operation.linear(positive, [1 / 255], [0.0]) do
      Math.multiply(image, unit)
    end
  end

  @doc """
  Minimize metadata by keeping only the artist
  and copyright (if available).

  Removing metadata from an image can greatly reduce
  the overall size of an image. The proportional
  reduction is most noticeable with smaller images
  which are very common in web applications.

  Removing all metadata is a common option however
  with intellectual property concerns in mind
  this function will keep the artist and
  copyright fields if they exist in the original
  image EXIF. Creator/Author/Artist and Copyright in
  other fields like IPTC and XMP are not considered
  in the current implementation.

  On a 1000x500px image exported from Adobe Lightroom
  with metadata intact, removing the metadata
  results in am approximately 50% saving in file
  size due to the removal of most EXIF and all
  IPTC and XMP metadata.

  > #### Note {: .info}
  >
  > the minimized metadata is only materialized when the minimized image is saved.

  What the image needs to be shown as it is stays, as for
  `remove_metadata/2`: the frames and timing of an animation, the
  orientation, the gain map of an UltraHDR image and an ICC profile
  that is not sRGB.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, image_with_minimal_metadata}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, minimized} = Image.minimize_metadata(image)
      iex> Image.shape(minimized) == Image.shape(image)
      true

  """
  @doc subject: "Metadata"

  @spec minimize_metadata(image :: Vimage.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def minimize_metadata(%Vimage{} = image) do
    case exif(image) do
      {:ok, exif} ->
        with {:ok, cleaned} <- remove_metadata(image) do
          put_copyright_and_artist(cleaned, exif)
        end

      # No exif data (or unreadable exif data) means there is none to
      # preserve.
      {:error, _no_exif} ->
        remove_metadata(image)
    end
  end

  defp put_copyright_and_artist(image, exif) do
    VipsImage.mutate(image, fn mut_img ->
      if exif[:copyright] do
        Exif.put_metadata(mut_img, :copyright, exif[:copyright])
      end

      if exif[:artist] do
        Exif.put_metadata(mut_img, :artist, exif[:artist])
      end

      :ok
    end)
  end

  @doc """
  Minimize metadata while keeping a caller-selected subset of
  EXIF fields. Same as `minimize_metadata/1` but lets the
  caller control exactly which fields survive — useful when a
  CDN-style `metadata=copyright` flag should preserve only the
  copyright tag, for example.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:keep` is a list of EXIF field atoms to preserve. Any
    field present on the source image *and* listed in `:keep`
    is rewritten onto the minimised image; everything else is
    stripped. Default `[:copyright, :artist]` (matches
    `minimize_metadata/1`). Pass `[]` to strip every EXIF
    field.

  ### Returns

  * `{:ok, image_with_minimal_metadata}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> {:ok, _stripped} = Image.minimize_metadata(image, keep: [:copyright])

  """
  @doc subject: "Metadata"
  @doc since: "0.67.0"

  @spec minimize_metadata(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def minimize_metadata(%Vimage{} = image, options) when is_list(options) do
    keep = Keyword.get(options, :keep, [:copyright, :artist])

    case exif(image) do
      {:ok, exif} ->
        with {:ok, cleaned} <- remove_metadata(image) do
          put_kept_metadata(cleaned, exif, keep)
        end

      # No exif data (or unreadable exif data) means there is none to
      # preserve.
      {:error, _no_exif} ->
        remove_metadata(image)
    end
  end

  @doc """
  Minimize metadata by keeping only the artist
  and copyright (if available).

  See also `Image.minimize_metadata/1`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `image_with_minimal_metadata`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> minimized = Image.minimize_metadata!(image)
      iex> Image.shape(minimized) == Image.shape(image)
      true

  """
  @doc subject: "Metadata"

  @spec minimize_metadata!(image :: Vimage.t()) :: Vimage.t() | no_return()
  def minimize_metadata!(%Vimage{} = image) do
    case minimize_metadata(image) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Minimize metadata while keeping a caller-selected subset of
  EXIF fields. Raises on error. See `minimize_metadata/2` for
  argument and option documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See
    `minimize_metadata/2` for the options.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> minimized = Image.minimize_metadata!(image, keep: [:copyright])
      iex> Image.shape(minimized) == Image.shape(image)
      true

  """
  @doc subject: "Metadata"
  @doc since: "0.67.0"

  @spec minimize_metadata!(image :: Vimage.t(), options :: Keyword.t()) ::
          Vimage.t() | no_return()
  def minimize_metadata!(%Vimage{} = image, options) when is_list(options) do
    case minimize_metadata(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  defp put_kept_metadata(image, _exif, []) do
    {:ok, image}
  end

  defp put_kept_metadata(image, exif, keep) when is_list(keep) do
    VipsImage.mutate(image, fn mut_img ->
      Enum.each(keep, fn field ->
        if value = Map.get(exif, field) do
          Exif.put_metadata(mut_img, field, value)
        end
      end)

      :ok
    end)
  end

  @doc """
  Returns whether an image carries metadata that describes the
  picture: EXIF (with its thumbnail), XMP, IPTC, PNG text chunks
  or a GIF comment.

  These are what `Image.remove_metadata/2` and `strip_metadata: true`
  in `Image.write/3` remove and what can identify a person, a device
  or a place. What the image needs to be shown as it is, such as its
  ICC profile, orientation or the frames of an animation, is not
  counted. Use `Image.Privacy.scan/1` to find which data identifies.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `true` or `false`. `true` is also returned if libvips cannot
    list the image's header fields, since they may hold anything.

  ### Examples

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> Image.has_metadata?(image)
      true

      iex> image = Image.open!("./test/support/images/penguin_with_alpha.png")
      iex> Image.has_metadata?(image)
      false

  """
  @doc subject: "Metadata", since: "1.3.0"

  @spec has_metadata?(image :: Vimage.t()) :: boolean()

  def has_metadata?(%Vimage{} = image) do
    case VipsImage.header_field_names(image) do
      {:ok, names} -> Enum.any?(names, &describes_image?/1)
      # Fields that cannot be listed may hold anything.
      {:error, _reason} -> true
    end
  end

  defp describes_image?(name) when name in @describing_fields do
    true
  end

  defp describes_image?(name) do
    String.starts_with?(name, @describing_prefixes)
  end

  @doc """
  Remove metadata from an image returning
  an updated image or raising an exception.

  This can significantly reduce the size of
  an image file.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `fields` is a list of metadata field names
    as strings. The default is all that the image
    does not need to be shown as it is, see the notes
    below. There are some special field
    names interpreted by `Image` to simplify
    metadata removal these are:

    * `:exif` which means remove all
      [EXIF](https://en.wikipedia.org/wiki/Exif) metadata,
      including the EXIF thumbnail and each EXIF tag libvips
      holds as a separate `exif-ifd…` field. The orientation
      is kept so the image still displays upright.

    * `:iptc` which means remove all
      [IPTC](https://en.wikipedia.org/wiki/IPTC_Information_Interchange_Model) metadata.

    * `:xmp` which means remove all
      [xmp](https://en.wikipedia.org/wiki/Extensible_Metadata_Platform) data.

  ## Notes

  * What the image needs to be shown as it is stays by default: the
    frames and timing of an animation, the orientation, the gain map
    of an UltraHDR image and an ICC profile that is not sRGB. To be
    rid of them too, use `Image.autorotate/1`,
    `Image.GainMap.remove/1` and `Image.to_colorspace/2` first.

  * The available field names (ie. metadata fields)
    in an image can be returned with a call to
    `VipsImage.header_field_names/1`.

  * Errors removing metadata fields are not propagated
    into the return for this function. Errors might occur
    when attempting to remove metadata fields that
    do not exist in the image.

  ### Returns

    * `{:ok, image_without_metadata_fields}`, or

    * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, cleaned} = Image.remove_metadata(image, :exif)
      iex> match?({:error, _no_exif}, Image.exif(cleaned))
      true

  """
  @doc subject: "Metadata"

  @spec remove_metadata(Vimage.t(), binary() | atom() | list(binary() | atom())) ::
          {:ok, Vimage.t()} | {:error, error()}

  def remove_metadata(image, fields \\ [])

  def remove_metadata(image, field) when not is_list(field) do
    remove_metadata(image, List.wrap(field))
  end

  def remove_metadata(image, []) do
    with {:ok, fields} <- VipsImage.header_field_names(image) do
      fields
      |> Enum.reject(&shows_image?(&1, image))
      |> remove_fields(image)
    end
  end

  def remove_metadata(%Vimage{} = image, fields) when is_list(fields) do
    fields
    |> Enum.flat_map(&metadata_field_names(image, &1))
    |> remove_fields(image)
  end

  defp remove_fields(fields, image) do
    VipsImage.mutate(image, fn mut_img ->
      Enum.each(fields, &VipsMutableImage.remove(mut_img, &1))
    end)
  end

  # Whether an image would look different without a field.
  defp shows_image?("orientation", _image) do
    true
  end

  defp shows_image?("gainmap" <> _name, _image) do
    true
  end

  defp shows_image?("icc-profile-data", image) do
    ICCProfile.required?(image)
  end

  defp shows_image?(field, image) when field in @animation_fields do
    match?({:ok, {pages, _page_height}} when pages > 1, page_layout(image, :remove_metadata))
  end

  defp shows_image?(_field, _image) do
    false
  end

  # An avatar is one picture cut from the image, so it has no frames, and no
  # gain map either.
  defp remove_avatar_metadata(image) do
    with {:ok, image} <- GainMap.remove(image),
         {:ok, image} <- remove_metadata(image, @animation_fields) do
      remove_metadata(image)
    end
  end

  # libvips holds each EXIF tag as an "exif-ifd…" field as well as the
  # "exif-data" blob, and rebuilds EXIF from those fields when it saves,
  # so removing EXIF removes them and the EXIF thumbnail too. The
  # orientation field is kept, so the image still displays upright.
  defp metadata_field_names(image, :exif) do
    case VipsImage.header_field_names(image) do
      {:ok, names} ->
        [
          "exif-data",
          "jpeg-thumbnail-data" | Enum.filter(names, &String.starts_with?(&1, "exif-ifd"))
        ]

      {:error, _reason} ->
        ["exif-data", "jpeg-thumbnail-data"]
    end
  end

  defp metadata_field_names(_image, field) when field in @metadata_names do
    [Map.fetch!(@metadata_fields, field)]
  end

  defp metadata_field_names(_image, field) do
    [field]
  end

  @doc """
  Remove metadata from an image returning
  an image or raising an exception.

  This can significant;y reduce the size of
  an image file.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `fields` is a list of metadata field names
    as strings. The default is all that the image
    does not need to be shown as it is, see the notes
    below. There are some special field
    names interpreted by `Image` to simplify
    metadata removal these are:

    * `:exif` which means remove all
      [EXIF](https://en.wikipedia.org/wiki/Exif) metadata,
      including the EXIF thumbnail and each EXIF tag libvips
      holds as a separate `exif-ifd…` field. The orientation
      is kept so the image still displays upright.

    * `:iptc` which means remove all
      [IPTC](https://en.wikipedia.org/wiki/IPTC_Information_Interchange_Model) metadata.

    * `:xmp` which means remove all
      [xmp](https://en.wikipedia.org/wiki/Extensible_Metadata_Platform) data.

  ## Notes

  * What the image needs to be shown as it is stays by default: the
    frames and timing of an animation, the orientation, the gain map
    of an UltraHDR image and an ICC profile that is not sRGB. To be
    rid of them too, use `Image.autorotate/1`,
    `Image.GainMap.remove/1` and `Image.to_colorspace/2` first.

  * The available field names (ie. metadata fields)
    in an image can be returned with a call to
    `VipsImage.header_field_names/1`.

  * Errors removing metadata fields are not propagated
    into the return for this function. Errors might occur
    when attempting to remove metadata fields that
    do not exist in the image.

  ### Returns

    * `image_without_metadata_fields`, or

    * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> cleaned = Image.remove_metadata!(image, :exif)
      iex> match?({:error, _no_exif}, Image.exif(cleaned))
      true

  """
  @doc subject: "Metadata"

  @spec remove_metadata!(Vimage.t(), binary() | atom() | list(binary() | atom())) ::
          Vimage.t() | no_return()
  def remove_metadata!(image, fields \\ []) do
    case remove_metadata(image, fields) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Create an image gradient the size of a given
  image, or the size of the given dimenssion.

  The gradient will be interpolated from the `start_color`
  value to the `finish_color` value.

  ### Arguments using a template image

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Arguments supplying a width and height

  * `width` is the width in pixels of the gradient image.

  * `height` is the height in pixels of the gradient image.

  * `options` is a keyword list of options. See
    `t:Image.Options.LinearGradient.linear_gradient_option/0`.

  ### Options

  * `:start_color` is an sRGB color which represents the starting
    color of the gradient. The color can be an
    integer between `0..255`, a three-or-four-element list of
    integers representing an RGB color, or an atom
    representing a CSS color name. The default is `:black`
    with 100% transparency.

  * `:finish_color` is an sRGB color which represents the the
    chroma key to be selected. The color can be an
    integer between `0..255`, a three-or-four-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:black` with 100% opacity.

  * `:angle` is a float or integer number of degrees of
    clockwise rotation applied to the gradient. The default
    is `0.0`. The number is normalized into the range `0..360`.

  ### Returns

  * `{:ok, gradient_image}`, or

  * `{:error, reason}`.

  ### Example

      # transparent_black and opaque_black are the default
      # start and finish values
      iex> transparent_black = [0, 0, 0, 0]
      iex> opaque_black = [0, 0, 0, 255]
      iex> Image.linear_gradient(100, 100, start_color: transparent_black, finish_color: opaque_black)
      iex> Image.linear_gradient(100, 100, start_color: :red, finish_color: :blue, angle: 42)

  """

  @doc subject: "Generator"

  @spec linear_gradient(Vimage.t()) :: {:ok, Vimage.t()} | {:error, error()}

  def linear_gradient(%Vimage{} = image) do
    linear_gradient(image, [])
  end

  @spec linear_gradient(Vimage.t(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def linear_gradient(%Vimage{} = image, options) do
    width = Image.width(image)
    height = Image.height(image)

    linear_gradient(width, height, options)
  end

  @spec linear_gradient(width :: pos_integer(), height :: pos_integer()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def linear_gradient(width, height) do
    linear_gradient(width, height, [])
  end

  @spec linear_gradient(width :: pos_integer(), height :: pos_integer(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def linear_gradient(width, height, options)
      when is_integer(width) and width > 0 and is_integer(height) and height > 0 do
    with {:ok, options} <- Image.Options.LinearGradient.validate_options(options) do
      linear_gradient(width, height, options.start_color, options.finish_color, options.angle)
    end
  end

  def linear_gradient(width, height, _options) do
    invalid_size(:linear_gradient, width, height)
  end

  # Three basic transforms are defined for 90, 180 and 270 degrees
  # and then a further adjustment with a 90 degree range to make
  # up the full requested angle.

  # Note that this implementation is a linear interpolation.
  # In a future release it may be possible to implement a quadratic
  # curve fit (see https://www.youtube.com/watch?v=vEvbNG-kRyY)

  # Vertical gradient
  defp linear_gradient(width, height, start, finish, angle) when angle == 0 or angle == 360 do
    use Image.Math

    # The distance image runs from 0 to 1 from the start to the end of the
    # gradient, and fades between the colors. The result is tagged as sRGB.
    with {:ok, xyz} <- Operation.xyz(width, height),
         {:ok, y} <- Operation.extract_band(xyz, @y_band) do
      d = y / height

      (d * finish + (1 - d) * start)
      |> Operation.copy(interpretation: :VIPS_INTERPRETATION_sRGB)
    end
  end

  # Horizontal gradient
  defp linear_gradient(width, height, start, finish, angle) when angle == 90 do
    use Image.Math

    # As for the vertical gradient, along the x axis.
    with {:ok, xyz} <- Operation.xyz(width, height),
         {:ok, x} <- Operation.extract_band(xyz, @x_band) do
      d = x / width

      (d * start + (1 - d) * finish)
      |> Operation.copy(interpretation: :VIPS_INTERPRETATION_sRGB)
    end
  end

  # 180 degree rotation is a synomym for a vertical gradient from finish to start
  defp linear_gradient(width, height, start, finish, angle) when angle == 180 do
    linear_gradient(width, height, finish, start, 0.0)
  end

  # 180 degree rotation is a synomym for a horizontal gradient from finish to start
  defp linear_gradient(width, height, start, finish, angle) when angle == 270 do
    linear_gradient(width, height, finish, start, 90.0)
  end

  # When creating a linear gradient on an angle we create the linear
  # vertical gradient and then rotate it. Since rotation will result in
  # the effective image area being smaller than the original image (and
  # will also be surrounded by black space pixels) we need to size the
  # gradient to be that size which, when center cropped, returns a gradient
  # of the required size.
  #
  # See: https://blog.webp.se/govips-gradient-en/

  defp linear_gradient(width, height, start, finish, angle) when angle < 360 do
    {angle, base_rotation} = adjust_angle(angle)

    r = angle / 180 * :math.pi()
    r2 = (90.0 - angle) / 180 * :math.pi()

    gradient_height = ceil(width * :math.cos(r2) + height * :math.cos(r))
    gradient_width = ceil(width * :math.sin(r2) + height * :math.sin(r))

    with {:ok, gradient} <-
           linear_gradient(gradient_width, gradient_height, start, finish, base_rotation),
         {:ok, rotated} <- rotate(gradient, angle) do
      crop(rotated, :center, :middle, width, height)
    end
  end

  defp adjust_angle(angle) when angle < 90 do
    {angle, 0.0}
  end

  defp adjust_angle(angle) when angle < 180 do
    {angle - 90.0, 90.0}
  end

  defp adjust_angle(angle) when angle < 270 do
    {angle - 180.0, 180.0}
  end

  defp adjust_angle(angle) when angle < 360 do
    {angle - 270.0, 270.0}
  end

  @doc """
  Create an image gradient the size of a given
  image, or the size of the given dimenssion or
  raises an exception.

  The gradient will be interpolated from the `start_color`
  value to the `finish_color` value.

  ### Arguments using a template image

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Arguments supplying a width and height

  * `width` is the width in pixels of the gradient image.

  * `height` is the height in pixels of the gradient image.

  * `options` is a keyword list of options. See
    `t:Image.Options.LinearGradient.linear_gradient_option/0`.

  ### Options

  * `:start_color` is an sRGB color which represents the starting
    color of the gradient. The color can be an
    integer between `0..255`, a three-or-four-element list of
    integers representing an RGB color, or an atom
    representing a CSS color name. The default is `:black`
    with 100% transparency.

  * `:finish_color` is an sRGB color which represents the the
    chroma key to be selected. The color can be an
    integer between `0..255`, a three-or-four-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:black` with 100% opacity.

  * `:angle` is a float or integer number of degrees of
    clockwise rotation applied to the gradient. The default
    is `0.0`. The number is normalized into the range `0..360`.

  ### Returns

  * `gradient_image`, or

  * raises an exception.

  ### Example

      # transparent_black and opaque_black are the default
      # start and finish values
      iex> transparent_black = [0, 0, 0, 0]
      iex> opaque_black = [0, 0, 0, 255]
      iex> Image.linear_gradient!(100, 100, start_color: transparent_black, finish_color: opaque_black)

  """

  @doc subject: "Generator"

  @spec linear_gradient!(Vimage.t()) :: Vimage.t() | no_return()

  def linear_gradient!(%Vimage{} = image) do
    linear_gradient!(image, [])
  end

  @spec linear_gradient!(Vimage.t(), options :: Keyword.t()) ::
          Vimage.t() | no_return()

  @spec linear_gradient!(width :: pos_integer(), height :: pos_integer()) ::
          Vimage.t() | no_return()

  def linear_gradient!(%Vimage{} = image, options) do
    case linear_gradient(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  def linear_gradient!(width, height)
      when is_number(width) and is_number(height) and width > 0 and height > 0 do
    linear_gradient!(width, height, [])
  end

  @spec linear_gradient!(width :: pos_integer(), height :: pos_integer(), options :: Keyword.t()) ::
          Vimage.t() | no_return()

  def linear_gradient!(width, height, options)
      when is_number(width) and is_number(height) and width > 0 and height > 0 do
    case linear_gradient(width, height, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns a radial gradient as an image.

  This image might then be composited over
  another image.

  ### Arguments

  * `width` is the width of the gradient in
    pixels.

  * `height` is the height of the gradient in
    pixels.

  * `options` is a keyword list of options. See
    `t:Image.Options.RadialGradient.radial_gradient_option/0`.

  ### Options

  * `:start_color` is an sRGB color which represents the starting
    color of the gradient. The color can be an
    integer between `0..255`, a three-or-four-element list of
    integers representing an RGB color, or an atom
    representing a CSS color name. The default is `:black`
    with 100% transparency.

  * `:finish_color` is an sRGB color which represents the the
    chroma key to be selected. The color can be an
    integer between `0..255`, a three-or-four-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:black` with 100% opacity.

  * `:feather` is the slope of the gradient. That is,
    how quickly the gradient moves from the `:start_color`
    color to the `:finish_color`. The valid range is
    `1..10` representing the smallest amount of feather
    (harshest transition) to the largest amount of
    feather (smoothest transition). The default is `1`.

  * `:radius` is the radius of the gradient: either a positive
    number, a scale in which `1` fully fills the space and `5`
    fills a small section of the center of the space, or
    `{:pixels, n}`, the distance in pixels from the centre at which
    the `:finish_color` is reached. The default is `2`. Beyond the
    radius every pixel is the `:finish_color`. `:feather` cannot be
    combined with a radius in pixels.

  * `:fade` is how the gradient moves from `:start_color` to
    `:finish_color` with the distance from the centre: `:linear`
    (the default), `:ease_in` (slowly near the centre), `:ease_out`
    (quickly near the centre, a soft-edged glow) or `:smooth` (slowly
    at both ends). See `t:Image.Options.RadialGradient.fade/0`.

  * `:x` is the horizontal centre of the gradient. An integer is
    a pixel offset from the left, or from the right when negative.
    A float is a fraction of the width, so `0.25` is a quarter of
    the way across. It may also be one of `:left`, `:center` or
    `:right`. A value outside the image, such as `-0.2` or `1.5`,
    places the centre off the canvas. The default is `:center`.

  * `:y` is the vertical centre of the gradient. An integer is a
    pixel offset from the top, or from the bottom when negative.
    A float is a fraction of the height. It may also be one of
    `:top`, `:middle` or `:bottom`, and like `:x` may lie outside
    the image. The default is `:middle`.

  ### Returns

  * `{:ok, gradient_image}`, or

  * `{:error, reason}`.

  ### Examples

      iex> {:ok, gradient} = Image.radial_gradient(30, 20)
      iex> Image.shape(gradient)
      {30, 20, 4}

      iex> {:ok, glow} = Image.radial_gradient(120, 60, x: :right, y: 0.0)
      iex> Image.shape(glow)
      {120, 60, 4}

      iex> {:ok, glow} =
      ...>   Image.radial_gradient(120, 60,
      ...>     start_color: [124, 77, 255, 140],
      ...>     finish_color: [124, 77, 255, 0],
      ...>     radius: {:pixels, 50},
      ...>     fade: :ease_out
      ...>   )
      iex> Image.get_pixel!(glow, 0, 0)
      [124.0, 77.0, 255.0, 0.0]

  """
  @doc subject: "Generator", since: "0.6.0"

  @spec radial_gradient(
          width :: pos_integer(),
          height :: pos_integer(),
          options :: Options.RadialGradient.radial_gradient_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def radial_gradient(width, height, options \\ [])

  def radial_gradient(width, height, options)
      when is_integer(width) and width > 0 and is_integer(height) and height > 0 do
    use Image.Math

    with {:ok, options} <- Options.RadialGradient.validate_options(options),
         {:ok, xyz} <- Operation.xyz(width, height) do
      center_x = gradient_center(options.x, width)
      center_y = gradient_center(options.y, height)
      xyz = xyz - [center_x, center_y]
      extent = gradient_extent(options, width, height)
      distance = (xyz[0] ** 2 + xyz[1] ** 2) ** 0.5 / extent

      # Beyond the radius the gradient holds its finish color rather than
      # extrapolating past it. min(distance, 1) is written as
      # (distance + 1 - |distance - 1|) / 2.
      d = (distance + 1 - Operation.abs!(distance - 1)) / 2
      weight = fade_weight(d, options.fade)

      radial_gradient = weight * options.finish_color + (weight * -1 + 1) * options.start_color

      Operation.copy(radial_gradient, interpretation: :VIPS_INTERPRETATION_sRGB)
    end
  end

  def radial_gradient(width, height, _options) do
    invalid_size(:radial_gradient, width, height)
  end

  # The distance from the centre, in pixels, at which the gradient
  # reaches its finish color.
  defp gradient_extent(%{radius: {:pixels, pixels}}, _width, _height) do
    pixels
  end

  defp gradient_extent(%{radius: radius, feather: feather}, width, height) do
    2 ** (feather * 0.05) * max(width, height) / radius
  end

  # How much of the finish color is mixed in at distance `d`, which runs
  # from 0 at the centre to 1 at the radius.
  defp fade_weight(d, :linear) do
    d
  end

  defp fade_weight(d, :ease_in) do
    use Image.Math

    d * d
  end

  defp fade_weight(d, :ease_out) do
    use Image.Math

    d * (d * -1 + 2)
  end

  defp fade_weight(d, :smooth) do
    use Image.Math

    d * d * (d * -2 + 3)
  end

  # The centre of a radial gradient along one axis of `size` pixels.
  defp gradient_center(location, _size) when location in [:left, :top] do
    0
  end

  defp gradient_center(location, size) when location in [:center, :middle] do
    size / 2
  end

  defp gradient_center(location, size) when location in [:right, :bottom] do
    size
  end

  defp gradient_center(fraction, size) when is_float(fraction) do
    size * fraction
  end

  defp gradient_center(offset, size) when is_integer(offset) and offset < 0 do
    size + offset
  end

  defp gradient_center(offset, _size) when is_integer(offset) do
    offset
  end

  @doc """
  Returns a radial gradient as an image.

  This image might then be composited over
  another image.

  ### Arguments

  * `width` is the width of the gradient in
    pixels.

  * `height` is the height of the gradient in
    pixels.

  * `options` is a keyword list of options. See
    `t:Image.Options.RadialGradient.radial_gradient_option/0`.

  ### Options

  * `:start_color` is an sRGB color which represents the starting
    color of the gradient. The color can be an
    integer between `0..255`, a three-or-four-element list of
    integers representing an RGB color, or an atom
    representing a CSS color name. The default is `:black`
    with 100% transparency.

  * `:finish_color` is an sRGB color which represents the the
    chroma key to be selected. The color can be an
    integer between `0..255`, a three-or-four-element list of
    integers representing an RGB color or an atom
    representing a CSS color name. The default is
    `:black` with 100% opacity.

  * `:feather` is the slope of the gradient. That is,
    how quickly the gradient moves from the `:start_color`
    color to the `:finish_color`. The valid range is
    `1..10` representing the smallest amount of feather
    (harshest transition) to the largest amount of
    feather (smoothest transition). The default is `1`.

  * `:radius` is the radius of the gradient: either a positive
    number, a scale in which `1` fully fills the space and `5`
    fills a small section of the center of the space, or
    `{:pixels, n}`, the distance in pixels from the centre at which
    the `:finish_color` is reached. The default is `2`. Beyond the
    radius every pixel is the `:finish_color`. `:feather` cannot be
    combined with a radius in pixels.

  * `:fade` is how the gradient moves from `:start_color` to
    `:finish_color` with the distance from the centre: `:linear`
    (the default), `:ease_in` (slowly near the centre), `:ease_out`
    (quickly near the centre, a soft-edged glow) or `:smooth` (slowly
    at both ends). See `t:Image.Options.RadialGradient.fade/0`.

  * `:x` is the horizontal centre of the gradient: an integer pixel
    offset (from the right when negative), a float fraction of the
    width, or one of `:left`, `:center` or `:right`. The default is
    `:center`. See `radial_gradient/3`.

  * `:y` is the vertical centre of the gradient: an integer pixel
    offset (from the bottom when negative), a float fraction of the
    height, or one of `:top`, `:middle` or `:bottom`. The default is
    `:middle`.

  ### Returns

  * `gradient_image`, or

  * raises an exception.

  ### Example

      iex> gradient = Image.radial_gradient!(30, 20, start_color: :blue, finish_color: :green)
      iex> Image.shape(gradient)
      {30, 20, 4}

  """
  @doc subject: "Generator", since: "0.43.0"

  @spec radial_gradient!(
          width :: pos_integer(),
          height :: pos_integer(),
          options :: Options.RadialGradient.radial_gradient_options()
        ) ::
          Vimage.t() | no_return()

  def radial_gradient!(width, height, options \\ []) do
    case radial_gradient(width, height, options) do
      {:ok, gradient} -> gradient
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns the dominant sRGB color(s) of an image.

  Two methods are supported for identifying dominant
  colors:

  * `:histogram` (default) uses a coarse 3D RGB histogram
    (via `vips_hist_find_ndim`) and returns the centre of
    the most populated bins. It is fast and has no external
    dependencies beyond libvips itself.

  * `:imagequant` asks libvips to quantise the image with
    `libimagequant` (via `vips_gifsave_buffer`) and returns
    the resulting palette ordered by perceptual importance.
    This generally yields visually better dominant colors
    on photographic images, at the cost of running the
    quantiser.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:method` is either `:histogram` or `:imagequant`.
    The default is `#{inspect(@dominant_method)}`.

  * `:bins` is an integer number of color
    frequency bins the image is divided into.
    Only used when `method: :histogram`.
    The default is `#{@dominant_bins}`.

  * `:top_n` returns the top `n` most
    dominant colors in the image. The default
    is `#{@dominant_top_n}`. When `method: :imagequant`,
    `:top_n` is rounded up to the next power of two
    (clamped to the range `2..256`) to select the GIF
    palette bitdepth; the returned list is then truncated
    to `:top_n` entries.

  * `:effort` is an integer in the range `1..10` that
    controls the libimagequant CPU effort. Only used when
    `method: :imagequant`. The default is `#{@dominant_effort}`.

  * `:dither` is a float in the range `0.0..1.0` that
    controls the libimagequant dithering amount. Only used
    when `method: :imagequant`. The default is `#{@dominant_dither}`
    (no dithering, which preserves the palette colors exactly).

  ### Returns

  * `{:ok, [r, g, b]}` when `method: :histogram` and `top_n: 1`, or

  * `{:ok, [[r, g, b], ...]}` when `method: :histogram` and `top_n > 1`, or

  * `{:ok, [{r, g, b}, ...]}` when `method: :imagequant`, or

  * `{:error, reason}`.

  ### Notes

  * `image` will be converted to the `:srgb` colorspace
    and the dominant color will be returned as an sRGB
    value.

  ### Examples

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> Image.dominant_color(image)
      {:ok, [8, 8, 24]}

      iex> image = Image.open!("./test/support/images/image_with_alpha2.png")
      iex> Image.dominant_color(image)
      {:ok, [88, 88, 88]}

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> {:ok, palette} = Image.dominant_color(image, method: :imagequant, top_n: 4)
      iex> length(palette)
      4
      iex> Enum.all?(palette, fn {r, g, b} -> r in 0..255 and g in 0..255 and b in 0..255 end)
      true

  """
  @doc subject: "Image info", since: "0.3.0"

  @spec dominant_color(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, Pixel.t() | [Pixel.t()] | [{0..255, 0..255, 0..255}]}
          | {:error, error()}

  def dominant_color(%Vimage{} = image, options \\ []) do
    method = Keyword.get(options, :method, @dominant_method)
    count = Keyword.get(options, :top_n, @dominant_top_n)

    with {:ok, image} <- to_colorspace(image, :srgb) do
      case method do
        :histogram ->
          bins = Keyword.get(options, :bins, @dominant_bins)

          if has_alpha?(image) do
            dominant_color_alpha(image, bins, count)
          else
            dominant_color_no_alpha(image, bins, count)
          end

        :imagequant ->
          effort = Keyword.get(options, :effort, @dominant_effort)
          dither = Keyword.get(options, :dither, @dominant_dither)
          dominant_color_imagequant(image, count, effort, dither)

        other ->
          {:error,
           %Image.Error{
             reason: :invalid_option,
             operation: :dominant_color,
             value: {:method, other},
             message:
               "Invalid :method option. Expected :histogram or :imagequant. Got #{inspect(other)}."
           }}
      end
    end
  end

  @doc """
  Returns the dominant sRGB color of an image
  or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  See `dominant_color/2` for the full list of options,
  including `:method` for selecting between the `:histogram`
  and `:imagequant` backends.

  ### Returns

  * The dominant color (see `dominant_color/2` for the
    shape of the return value), or

  * raises an exception.

  ### Notes

  * `image` will be converted to the `:srgb` colorspace
    and the dominant color will be returned as an sRGB
    list.

  ### Examples

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> Image.dominant_color!(image)
      [8, 8, 24]

      iex> image = Image.open!("./test/support/images/image_with_alpha2.png")
      iex> Image.dominant_color!(image)
      [88, 88, 88]

  """

  @doc subject: "Image info", since: "0.43.0"

  @spec dominant_color!(image :: Vimage.t(), options :: Keyword.t()) ::
          Pixel.t() | [Pixel.t()] | [{0..255, 0..255, 0..255}] | no_return()
  def dominant_color!(%Vimage{} = image, options \\ []) do
    case dominant_color(image, options) do
      {:ok, dominant_color} -> dominant_color
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # hist_find_ndim returns the following per https://github.com/libvips/libvips/discussions/3537
  # It's just a 5 x 5 x 5 matrix, so a cube. Maybe imagine a Rubik's cube, except 5x5x5, not 3x3x3?

  # If you hold the cube with one face towards you, you'll see a 5x5 grid. That's the (x, y) you pass
  # to get_pixel(). The five numbers you get back are the five tiny cubes behind the one you picked at (x, y).

  # Each cube holds a number, and that's the number of pixels which fell into that RGB bucket.
  # So (for example) the first number from the five at (0, 0) is the number of pixels w
  # here R, G and B are all between 0 and 51, so blackish pixels.

  defp dominant_color_no_alpha(image, bins, count) do
    with {:ok, histogram} <- Operation.hist_find_ndim(image, bins: bins),
         {:ok, unfolded} <- Operation.bandunfold(histogram) do
      find_maximum(unfolded, bins, count)
    end
  end

  # Suggestion by @jcupitt from https://github.com/libvips/libvips/discussions/3692
  # Take just the alpha and count the number of 0 pixels.
  # Flatten the RGBA image with 0 as the background colour and count significant colours as before
  # Subtract the number of alpha zeros from the bin at (0, 0, 0), since
  # all the alpha 0 pixels will have gone into that bin
  # Find the max position.  Thanks to @akash-akya for the assist.

  defp dominant_color_alpha(image, bins, count) do
    with {:ok, alpha_black_pixel_count} <- alpha_black_pixel_count(image[-1]),
         {:ok, flattened} <- flatten(image),
         {:ok, histogram} <- Operation.hist_find_ndim(flattened, bins: bins),
         {:ok, [black | remaining_pixels]} <- Operation.getpoint(histogram, 0, 0),
         pixel = [max(black - alpha_black_pixel_count, 0) | remaining_pixels],
         {:ok, histogram} <-
           Image.mutate(histogram, &Image.Vips.MutableOperation.draw_rect(&1, pixel, 0, 0, 1, 1)),
         {:ok, unfolded} <- Operation.bandunfold(histogram) do
      find_maximum(unfolded, bins, count)
    end
  end

  defp find_maximum(histogram, bins, count) do
    with {:ok, {_c, maxima}} <- Operation.max(histogram, size: count) do
      dominant_colors(maxima, bins)
    end
  end

  defp dominant_colors(%{"out-array": v, "x-array": x, "y-array": y}, bins) do
    bin_size = @max_rgb_band_value / bins

    colors =
      [v, x, y]
      |> Enum.zip()
      |> Enum.map(fn {v, x, y} ->
        r = bin_size / 2 + bin_size * Integer.floor_div(x, bins)
        b = bin_size / 2 + bin_size * Integer.mod(x, bins)
        g = bin_size / 2 + bin_size * y
        {v, [round(r), round(g), round(b)]}
      end)

    if length(colors) == 1 do
      {:ok, elem(hd(colors), 1)}
    else
      sorted_by_descending_frequency =
        colors
        |> Enum.sort()
        |> Enum.map(&elem(&1, 1))
        |> Enum.reverse()

      {:ok, sorted_by_descending_frequency}
    end
  end

  # Extract dominant colors using libimagequant via vips_gifsave_buffer.
  #
  # libvips does not expose vips_quantise as a standalone operation, so we
  # ask it to write a quantised GIF to an in-memory buffer and then read the
  # resulting Global Color Table back out. libimagequant orders palette
  # entries by perceptual importance, so the returned list is already sorted
  # from most to least dominant.
  defp dominant_color_imagequant(image, count, effort, dither) do
    bitdepth = dominant_bitdepth(count)

    with {:ok, image} <- flatten_if_alpha(image),
         {:ok, buffer} <-
           Operation.gifsave_buffer(image,
             bitdepth: bitdepth,
             effort: effort,
             dither: dither
           ),
         {:ok, palette} <- parse_gif_global_color_table(buffer) do
      {:ok, Enum.take(palette, count)}
    end
  end

  defp flatten_if_alpha(image) do
    if has_alpha?(image) do
      flatten(image)
    else
      {:ok, image}
    end
  end

  # Map a desired number of colors to a GIF bitdepth (1..8), rounding up to
  # the next power of two. libvips rejects bitdepth 0, so we clamp to 1.
  defp dominant_bitdepth(count) when is_integer(count) and count > 0 do
    count
    |> max(2)
    |> min(256)
    |> :math.log2()
    |> :math.ceil()
    |> trunc()
    |> max(1)
    |> min(8)
  end

  # Parse the Global Color Table from a GIF buffer produced by vips_gifsave.
  # See https://www.w3.org/Graphics/GIF/spec-gif89a.txt §18 (Logical Screen
  # Descriptor) for the header layout used here.
  defp parse_gif_global_color_table(
         <<"GIF", _version::binary-size(3), _w::16-little, _h::16-little, packed::8, _bg::8,
           _aspect::8, rest::binary>>
       ) do
    gct_flag = Bitwise.band(Bitwise.bsr(packed, 7), 1)
    gct_size_code = Bitwise.band(packed, 0x07)

    if gct_flag == 1 do
      gct_entries = Bitwise.bsl(1, gct_size_code + 1)
      gct_bytes = gct_entries * 3
      <<gct::binary-size(^gct_bytes), _::binary>> = rest
      {:ok, for(<<r::8, g::8, b::8 <- gct>>, do: {r, g, b})}
    else
      {:error,
       %Image.Error{
         reason: :invalid_gif,
         operation: :dominant_color,
         message: "GIF buffer does not contain a Global Color Table"
       }}
    end
  end

  defp parse_gif_global_color_table(_other) do
    {:error,
     %Image.Error{
       reason: :invalid_gif,
       operation: :dominant_color,
       message: "Could not parse GIF buffer produced by libvips"
     }}
  end

  defp alpha_black_pixel_count(alpha) do
    with {:ok, transparent} <-
           Operation.relational_const(alpha, :VIPS_OPERATION_RELATIONAL_EQUAL, [0.0]),
         {:ok, histogram} <- Operation.hist_find(transparent),
         {:ok, {count, _}} <- Operation.max(histogram) do
      {:ok, round(count)}
    end
  end

  @doc """
  Returns the histogram for an image.

  The histogram is returned as a `t:Vix.Vips.Image.t/0`
  that is a 255 by 1 pixel image with the same numbers of
  bands as the source image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, histogram_image}`, or

  * `{:error, reason}`.

  ### Notes

  The returned image is is organized
  as a 256x1 pixel image with
  the same number of bands as the original
  image.

  Each pixel on the image returns the *count*
  of pixels in the original image that are
  in that 1/256th part of the image.

  Each band is separated into 1/256ths individually.
  For an RGB image the first number of the
  pixel element of the histogram is the count of the
  number of pixels in the red band, the second the count
  of pixels in the green band and the third a count of
  the pixels in the blue band.

  ### Example

      iex> image = Image.new!(3, 3, color: [0, 128, 0])
      iex> {:ok, _histogram} = Image.histogram(image)

      # Here is the returned list (which is just a way of
      # visualing the histogram). The first entry of `[9, 0, 9]`
      # is saying "in the first 1/256th of values, there are 9 pixels
      # in the red band and 9 pixels in the blue band". Later on,
      # in the 128th entry, we can see there are 9 pixels in the green
      # band and none in the red and blue bands.

      histogram |> Image.to_nx!() |> Nx.to_list()
      [
        [
          [9, 0, 9],
          [0, 0, 0],
          ...
          [0, 9, 0],
          ...
          [0, 0, 0],
          [0, 0, 0]
        ]
      ]

  """
  @doc subject: "Clusters", since: "0.3.0"

  @spec histogram(Vimage.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def histogram(%Vimage{} = image) do
    Operation.hist_find(image)
  end

  @doc """
  Returns the [color difference](https://en.wikipedia.org/wiki/Color_difference)
  between two colors calculated using the
  [CIE](https://cie.co.at) [ΔE*](https://en.wikipedia.org/wiki/Color_difference#CIELAB_ΔE*)
  algorithms.

  The available difference algorithms are:

  * [CIDE2000](https://en.wikipedia.org/wiki/Color_difference#CIEDE2000).

  * [CIE CMC](https://en.wikipedia.org/wiki/Color_difference#CMC_l:c_(1984)).

  * [CIE 1976](https://en.wikipedia.org/wiki/Color_difference#CIE76).

  ### Arguments

  * `color_1` which can be specified as a single integer
    or a list of integers representing the color.
    The color can also be supplied as a CSS color name as a
    string or atom. For example: `:misty_rose`. Lastly, the
    color can be supplied as a hex string like `#ffe4e1`. See
    `Color.new/2` from the Color library.

  * `color_2` which is specified in the same manner as `color_1`.

  * `version` is one of `:de00` (the default), `:decmc` or `:de76`.

  ### Returns

  * `{:ok, int_distance}` where `int_distance` is `0`
    when the colors are identical and `100` when they are completely
    different.

  * `{:error, reason}`.

  ### Examples

      iex> Image.delta_e([0,0,0], [0,0,0])
      {:ok, 0.0}

      iex> Image.delta_e([0,0,0], [255,255,255])
      {:ok, 100.0}

  """
  @doc subject: "Color Difference", since: "0.49.0"
  @spec delta_e(
          color_1 :: Vimage.t() | Pixel.t(),
          color_2 :: Vimage.t() | Pixel.t(),
          version :: :de76 | :de00 | :decmc
        ) :: {:ok, float()} | {:error, error()}
  def delta_e(color_1, color_2, version \\ @default_delta_e_version)

  def delta_e(%Vimage{} = image_1, color_2, version) do
    with {:ok, color_1} <- get_pixel(image_1, 0, 0) do
      delta_e(color_1, color_2, version)
    end
  end

  def delta_e(color_1, %Vimage{} = image_2, version) do
    with {:ok, color_2} <- get_pixel(image_2, 0, 0) do
      delta_e(color_1, color_2, version)
    end
  end

  def delta_e(color_1, color_2, version) do
    with {:ok, version} <- validate_delta_e_version(version),
         {:ok, color_1} <- Image.Error.put_operation(Pixel.to_srgb(color_1), :delta_e),
         {:ok, color_2} <- Image.Error.put_operation(Pixel.to_srgb(color_2), :delta_e),
         {:ok, color_1_image} <- new(1, 1, color: color_1),
         {:ok, color_2_image} <- new(1, 1, color: color_2),
         {:ok, difference} <- color_difference(version, color_1_image, color_2_image),
         {:ok, [delta_e | _]} <- Operation.getpoint(difference, 0, 0) do
      {:ok, delta_e}
    end
  end

  defp color_difference(:de00, color_1_image, color_2_image) do
    Operation.de00(color_1_image, color_2_image)
  end

  defp color_difference(:de76, color_1_image, color_2_image) do
    Operation.de76(color_1_image, color_2_image)
  end

  defp color_difference(:decmc, color_1_image, color_2_image) do
    Operation.decmc(color_1_image, color_2_image)
  end

  @doc """
  Returns the [color difference](https://en.wikipedia.org/wiki/Color_difference)
  between two colors calculated using the
  [CIE](https://cie.co.at) [ΔE*](https://en.wikipedia.org/wiki/Color_difference#CIELAB_ΔE*)
  algorithms or raises an exception.

  The available difference algorithms are:

  * [CIDE2000](https://en.wikipedia.org/wiki/Color_difference#CIEDE2000).

  * [CIE CMC](https://en.wikipedia.org/wiki/Color_difference#CMC_l:c_(1984)).

  * [CIE 1976](https://en.wikipedia.org/wiki/Color_difference#CIE76).

  ### Arguments

  * `color_1` which can be specified as a single integer
    or a list of integers representing the color.
    The color can also be supplied as a CSS color name as a
    string or atom. For example: `:misty_rose`. Lastly, the
    color can be supplied as a hex string like `#ffe4e1`. See
    `Color.new/2` from the Color library.

  * `color_2` which is specified in the same manner as `color_1`.

  * `version` is one of `:de00` (the default), `:decmc` or `:de76`.

  ### Returns

  * `distance` where `distance` is a float that is `0.0`
    when the colors are identical and `100.0` when they are
    completely different, or

  * raises an exception.

  ### Examples

      iex> Image.delta_e!([0,0,0], [0,0,0])
      0.0

      iex> Image.delta_e!([0,0,0], [255,255,255])
      100.0

      iex> Image.delta_e!([0,0,0], :misty_rose)
      iex> |> Float.round(3)
      90.155

      iex> Image.delta_e!(:green, :misty_rose)
      iex> |> Float.round(3)
      52.937

      iex> Image.delta_e!(:green, :misty_rose, :de76)
      iex> |> Float.round(4)
      88.5516

  """
  @doc subject: "Color Difference", since: "0.51.0"

  @spec delta_e!(
          color_1 :: Vimage.t() | Pixel.t(),
          color_2 :: Vimage.t() | Pixel.t(),
          version :: :de76 | :de00 | :decmc
        ) :: float() | no_return()
  def delta_e!(color_1, color_2, version \\ @default_delta_e_version) do
    case delta_e(color_1, color_2, version) do
      {:ok, delta_e} -> delta_e
      {:error, reason} -> raise Image.Error, reason
    end
  end

  defp validate_delta_e_version(version) when version in @delta_e_versions do
    {:ok, version}
  end

  defp validate_delta_e_version(version) do
    message =
      "Invalid delta_e version #{inspect(version)}. " <>
        "Version must be one of #{inspect(@delta_e_versions)}"

    {:error,
     %Image.Error{reason: :invalid_argument, operation: :delta_e, value: version, message: message}}
  end

  @doc """
  Applies [K-means](https://en.wikipedia.org/wiki/K-means_clustering)
  clustering to the colors of an image and returns the color of each
  cluster.

  The pixels are first binned into a color histogram by
  `Image.ColorHistogram.from_image/1`, and the bins are clustered in
  the Oklab color space by `Color.Palette.KMeans.fit/3`, each weighted
  by its pixel count. Clusters therefore reflect how much of the image
  each color covers, not just which colors occur.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:num_clusters` is the largest number of clusters into which the
    colors of the image are partitioned. The default is
    `#{@default_clusters}`. An image with fewer distinct colors
    returns fewer clusters.

  * `:seed` is an integer that seeds the choice of the initial
    centroids. The default is `0`. The same image and options always
    return the same clusters.

  * `:ab_weight`, `:max_iterations` and `:tolerance` are passed to
    `Color.Palette.KMeans.fit/3`.

  ### Returns

  * `{:ok, list_of_colors}` where each color is a pixel in the
    interpretation of `image`, heaviest cluster first, or

  * `{:error, reason}`.

  ### Notes

  * Pixels whose alpha is below 128 are not clustered.

  * The colors of a 16-bit image are clustered at 8 bits per channel.

  ### Example

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> {:ok, colors} = Image.k_means(image, num_clusters: 4)
      iex> length(colors)
      4
      iex> Enum.all?(colors, fn color -> length(color) == 3 end)
      true

  """
  @doc subject: "Clusters", since: "0.49.0"
  @spec k_means(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, list(Pixel.t())} | {:error, error()}
  def k_means(%Vimage{} = image, options \\ []) do
    with {:ok, num_clusters, fit_options} <-
           k_means_options(options, :num_clusters, :k_means),
         {:ok, histogram} <- Image.ColorHistogram.from_image(image),
         {:ok, clusters} <-
           Image.ColorHistogram.fit(histogram, num_clusters, fit_options, :k_means),
         {:ok, target} <- Image.new(1, 1, color: [0, 0, 0], colorspace: colorspace(image)) do
      clusters_to_pixels(clusters, target)
    end
  end

  # The cluster count option is checked here, and unknown options
  # rejected, so errors carry the option as the caller named it.
  # `Color.Palette.KMeans.fit/3` checks the values of the others.
  defp k_means_options(options, count_key, operation) do
    {count, fit_options} = Keyword.pop(options, count_key, @default_clusters)

    if is_integer(count) and count >= 1 do
      validate_fit_options(fit_options, count, operation)
    else
      {:error,
       %Image.Error{
         reason: :invalid_option,
         operation: operation,
         value: {count_key, count},
         message: "#{inspect(count_key)} must be a positive integer. Found #{inspect(count)}"
       }}
    end
  end

  defp validate_fit_options(fit_options, count, operation) do
    case Enum.find(fit_options, &unknown_fit_option?/1) do
      nil ->
        {:ok, count, fit_options}

      {key, value} ->
        {:error,
         %Image.Error{
           reason: :invalid_option,
           operation: operation,
           value: {key, value},
           message: "Unknown option #{inspect(key)}"
         }}
    end
  end

  defp unknown_fit_option?({key, _value}) do
    key not in @k_means_fit_options
  end

  defp clusters_to_pixels(clusters, target) do
    result = Enum.reduce_while(clusters, {:ok, []}, &add_cluster_pixel(&1, &2, target))
    reverse_pixels(result)
  end

  defp add_cluster_pixel(%{centroid: centroid}, {:ok, pixels}, target) do
    rgb = Image.ColorHistogram.to_srgb(centroid)

    case Pixel.to_pixel(target, rgb) do
      {:ok, pixel} -> {:cont, {:ok, [pixel | pixels]}}
      {:error, reason} -> {:halt, {:error, reason}}
    end
  end

  defp reverse_pixels({:ok, pixels}) do
    {:ok, Enum.reverse(pixels)}
  end

  defp reverse_pixels(error) do
    error
  end

  @doc """
  Applies [K-means](https://en.wikipedia.org/wiki/K-means_clustering)
  clustering to the colors of an image and returns the color of each
  cluster, or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See `Image.k_means/2`.

  ### Returns

  * `list_of_colors`, heaviest cluster first, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> image |> Image.k_means!(num_clusters: 4) |> length()
      4

  """
  @doc subject: "Clusters", since: "0.49.0"
  @spec k_means!(image :: Vimage.t(), options :: Keyword.t()) ::
          list(Pixel.t()) | no_return()
  def k_means!(%Vimage{} = image, options \\ []) do
    case k_means(image, options) do
      {:ok, k_means} -> k_means
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Reduces the number of colors in an image.

  Clusters the colors of the image as `Image.k_means/2` does and then
  re-colors each pixel with the color of the cluster its color bin was
  assigned to.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:colors` is the largest number of distinct colors in the
    returned image. The default is `#{@default_clusters}`. An image
    with fewer distinct colors returns fewer.

  * `:seed`, `:ab_weight`, `:max_iterations` and `:tolerance` are as
    for `Image.k_means/2`.

  ### Notes

  * Each pixel is re-colored according to its color bin: the top five
    bits of each sRGB channel, the same bins the clustering uses.

  * Clustering is performed in the `:srgb` colorspace and the
    result is converted back to the colorspace of `image`. The
    colors of a 16-bit image are therefore drawn from an 8-bit
    palette. An alpha band is kept unchanged.

  * If the intent is to reduce colors in order to
    reduce the size of an image file it is strongly advised to
    use the appropriate arguments when calling `Image.write/2`.

  ### Returns

  * `{:ok, reduced_colors_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> red = Image.new!(2, 2, color: [255, 0, 0])
      iex> blue = Image.new!(2, 2, color: [0, 0, 255])
      iex> image = Image.join!([red, blue], across: 2)
      iex> {:ok, reduced} = Image.reduce_colors(image, colors: 2)
      iex> Image.shape(reduced)
      {4, 2, 3}

  """
  @doc subject: "Clusters", since: "0.50.0"
  @spec reduce_colors(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def reduce_colors(%Vimage{} = image, options \\ []) do
    case do_reduce_colors(image, options) do
      {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :reduce_colors)}
      other -> other
    end
  end

  defp do_reduce_colors(image, options) do
    with {:ok, colors, fit_options} <- k_means_options(options, :colors, :reduce_colors),
         ab_weight = Keyword.get(fit_options, :ab_weight, @default_ab_weight),
         {:ok, srgb} <- to_colorspace(image, :srgb),
         {:ok, histogram} <- Image.ColorHistogram.from_image(srgb),
         {:ok, clusters} <-
           Image.ColorHistogram.fit(histogram, colors, fit_options, :reduce_colors),
         {:ok, lut} <- color_lut(histogram, clusters, ab_weight, has_alpha?(srgb)),
         {:ok, index} <- Image.ColorHistogram.index_image(srgb),
         {:ok, recolored} <- Operation.maplut(index, lut),
         {:ok, recolored} <- restore_alpha(recolored, srgb) do
      # Clustering happens in :srgb, so the result is returned to the
      # colorspace the caller passed in.
      to_colorspace(recolored, colorspace(image))
    end
  end

  # A one-row, three-band lookup table with one entry per color bin: the
  # sRGB color of the cluster nearest to the bin's mean. Bins no binned
  # pixel falls in are only reached by transparent pixels, which get the
  # cluster nearest to the bin's centre; without alpha there are none.
  defp color_lut(_histogram, [], _ab_weight, _alpha?) do
    {:error,
     %Image.Error{
       reason: :no_opaque_pixels,
       operation: :reduce_colors,
       message: "Image has no opaque pixels from which to reduce colors"
     }}
  end

  defp color_lut(histogram, clusters, ab_weight, alpha?) do
    palette =
      Enum.map(clusters, fn %{centroid: centroid} ->
        {centroid, :erlang.list_to_binary(Image.ColorHistogram.to_srgb(centroid))}
      end)

    occupied =
      Map.new(histogram.bins, fn {index, oklab, _count} ->
        {index, nearest_color(oklab, palette, ab_weight)}
      end)

    empty = empty_bin_color(alpha?, palette, ab_weight)

    lut =
      for index <- 0..(Image.ColorHistogram.bin_count() - 1), into: <<>> do
        Map.get_lazy(occupied, index, fn -> empty.(index) end)
      end

    VipsImage.new_from_binary(lut, Image.ColorHistogram.bin_count(), 1, 3, :VIPS_FORMAT_UCHAR)
  end

  defp empty_bin_color(true, palette, ab_weight) do
    fn index ->
      index
      |> Image.ColorHistogram.bin_centre()
      |> Image.ColorHistogram.to_oklab()
      |> nearest_color(palette, ab_weight)
    end
  end

  defp empty_bin_color(false, _palette, _ab_weight) do
    fn _index -> <<0, 0, 0>> end
  end

  defp nearest_color(oklab, palette, ab_weight) do
    {_centroid, rgb} =
      Enum.min_by(palette, fn {centroid, _rgb} -> oklab_distance(oklab, centroid, ab_weight) end)

    rgb
  end

  defp oklab_distance({l1, a1, b1}, {l2, a2, b2}, ab_weight) do
    delta_l = l1 - l2
    delta_a = a1 - a2
    delta_b = b1 - b2
    delta_l * delta_l + ab_weight * (delta_a * delta_a + delta_b * delta_b)
  end

  defp restore_alpha(recolored, srgb) do
    if has_alpha?(srgb) do
      with {:ok, alpha} <- Operation.extract_band(srgb, bands(srgb) - 1),
           {:ok, alpha} <- Operation.cast(alpha, :VIPS_FORMAT_UCHAR) do
        Operation.bandjoin([recolored, alpha])
      end
    else
      {:ok, recolored}
    end
  end

  @doc """
  Reduces the number of colors in an image or
  raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See
    `Image.reduce_colors/2`.

  ### Returns

  * `reduced_colors_image`, or

  * raises an exception.

  ### Example

      iex> red = Image.new!(2, 2, color: [255, 0, 0])
      iex> blue = Image.new!(2, 2, color: [0, 0, 255])
      iex> image = Image.join!([red, blue], across: 2)
      iex> image |> Image.reduce_colors!(colors: 2) |> Image.shape()
      {4, 2, 3}

  """
  @doc subject: "Clusters", since: "0.50.0"
  @spec reduce_colors!(image :: Vimage.t(), options :: Keyword.t()) ::
          Vimage.t() | no_return()
  def reduce_colors!(%Vimage{} = image, options \\ []) do
    case reduce_colors(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns the pixel value at the given image location.

  The returned pixel is a list of numbers where
  the length of the list is equal to the number
  of bands in the image.

  If the colorspace of the image is `:srgb` then
  the values are rounded.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `x` is an integer offset from the top
    left of the image along the `x` (width) axis.
    The number must be in the range `0..width - 1`.

  * `y` is an integer offset from the top
    left of the image along the `y` (height) axis.
    The number must be in the range `0..height - 1`.

  ### Returns

  * `{:ok, pixel_value}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(4, 4, color: [50, 100, 150])
      iex> Image.get_pixel(image, 3, 3)
      {:ok, [50, 100, 150]}

  """
  @doc subject: "Operation", since: "0.3.0"

  @spec get_pixel(Vimage.t(), non_neg_integer(), non_neg_integer()) ::
          {:ok, Pixel.t()} | {:error, error()}

  def get_pixel(%Vimage{} = image, x, y) do
    band_format = Image.band_format(image)

    with {:ok, values} <- Operation.getpoint(image, x, y) do
      values =
        case band_format do
          {:u, _} ->
            Enum.map(values, &round/1)

          _other ->
            values
        end

      {:ok, values}
    end
  end

  @doc """
  Returns the pixel value at the given image location
  or raises an exception.

  The returned pixel is a list of numbers where
  the length of the list is equal to the number
  of bands in the image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `x` is an integer offset from the top
    left of the image along the `x` (width) axis.
    The number must be in the range `0..width - 1`.

  * `y` is an integer offset from the top
    left of the image along the `y` (height) axis.
    The number must be in the range `0..height - 1`.

  ### Returns

  * `pixel_value`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(4, 4, color: [50, 100, 150])
      iex> Image.get_pixel!(image, 0, 0)
      [50, 100, 150]

  """
  @doc subject: "Operation", since: "0.26.0"

  @spec get_pixel!(Vimage.t(), non_neg_integer(), non_neg_integer()) ::
          Pixel.t() | no_return()

  def get_pixel!(%Vimage{} = image, x, y) do
    case get_pixel(image, x, y) do
      {:ok, pixel} -> pixel
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Mutate an image with through the given
  function.

  Mutations, like those functions in the
  `Image.Draw`, module are operations on
  a *copy* of the base image and operations
  are serialized through a gen_server in order
  to maintain thread safety.

  In order to perform multiple mutations without
  copying for each mutation,`Image.mutate/2` takes
  a function argument `fun` that is passed a
  `t:Vix.Vips.MutableImage.t/0` as a parameter. In that
  way several mutations can be safely applied without
  copying the image prior to each mutation.

  Although the image is not copied before each mutation,
  each mutable operation is still serialized behind
  a genserver to ensure thread safety.

  The functions in `Image.Draw` all support either
  a `t:Vix.Vips.Image.t/0` or a `t:Vix.Vips.MutableImage.t/0`
  as the image parameter.

  When the parameter `fun` returns, the mutation
  process is ended and a normal `t:Vix.Vips.Image.t/0`
  is returned.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `fun` is any 1-arity function that receives
    a `t:Vix.Vips.MutableImage.t/0` parameter. This function
    *must* return `:ok`, `{:ok, term}`, `{:error, reason}` or
    the mutable image.

  ### Returns

  * `{:ok, mutated_image}` when `fun` returns `:ok`, the
    mutable image or `{:ok, mutable_image}`, or

  * `{:ok, {mutated_image, term}}` when `fun` returns
    `{:ok, term}` or `{:ok, {mutable_image, term}}`, or

  * `{:error, reason}` when `fun` returns an error or any
    other value, or when the image cannot be read into
    memory (a truncated file, for example).

  ### Notes

  The image is copied and operations are serialized behind a gen_server.
  Only one copy is made but all operations will be serialized behind the
  gen_server. When the function returns, the gen_server is broken down and
  the underlying mutated `t:Vix.Vips.Image.t/0` is returned.

  ### Example

      iex> {:ok, image} = Image.open("./test/support/images/puppy.webp")
      iex> {:ok, _mutated_copy} =
      ...>   Image.mutate(image, fn mut_image ->
      ...>     cx = cy = div(Image.height(image), 2)
      ...>     {:ok, _image} = Image.Draw.circle(mut_image, cx, cy, 100, color: :green)
      ...>   end)

  """
  @doc subject: "Operation", since: "0.7.0"

  @spec mutate(Vimage.t(), (MutableImage.t() -> any())) ::
          {:ok, Vimage.t()} | {:ok, {Vimage.t(), term()}} | {:error, error()}

  def mutate(%Vimage{} = image, fun) when is_function(fun, 1) do
    case VipsImage.mutate(image, &checked_mutation(fun, &1)) do
      {:error, reason} -> {:error, reason}
      {:ok, {%Vimage{} = image, {%MutableImage{} = _mut, term}}} -> {:ok, {image, term}}
      {:ok, {%Vimage{} = image, %MutableImage{} = _mut}} -> {:ok, image}
      {:ok, {%Vimage{} = image, term}} -> {:ok, {image, term}}
      {:ok, %Vimage{} = image} -> {:ok, image}
    end
  end

  # Vix raises for a callback result outside its contract; it is
  # returned as an error instead.
  defp checked_mutation(fun, mutable_image) do
    case fun.(mutable_image) do
      %MutableImage{} = mutated ->
        mutated

      :ok ->
        :ok

      {:ok, _result} = ok ->
        ok

      {:error, _reason} = error ->
        error

      other ->
        {:error,
         %Image.Error{
           reason: :invalid_argument,
           operation: :mutate,
           value: other,
           message:
             "The mutate function must return :ok, {:ok, term}, {:error, reason} " <>
               "or the mutable image. Found #{inspect(other, limit: 4)}"
         }}
    end
  end

  @doc """
  Converts an image to the given colorspace.

  Available colorspaces are returned from
  `Image.Interpretation.known_interpretations/0`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `colorspace` is any known colorspace. See
    `Image.Interpretation.known_interpretations/0`
    for a list of the known colorspaces.

  ### Notes

  * An image with an ICC profile that is not sRGB, such as a Display
    P3 photo, is converted by that profile, also when `colorspace` is
    `:srgb`. The result has the profile of sRGB instead.
    See `Image.ICCProfile.required?/1`.

  * The gain map of an UltraHDR image is removed when converting to
    a different colorspace, or by the image's ICC profile, because its
    gains are defined in the image's original colorspace. Converting to
    the image's own colorspace keeps it. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, image_in_new_colorspace}`, or

  * `{:error, reason}`.

  ### Example

      Image.to_colorspace(image, :bw)

  """
  @doc subject: "Color"

  @spec to_colorspace(Vimage.t(), Interpretation.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def to_colorspace(%Vimage{} = image, colorspace) do
    validated = Interpretation.validate_interpretation(colorspace)

    with {:ok, interpretation} <- Image.Error.put_operation(validated, :to_colorspace) do
      if convert_by_profile?(image, interpretation) do
        image
        |> ICCProfile.convert(interpretation)
        |> GainMap.drop()
      else
        image
        |> Operation.colourspace(interpretation)
        |> gain_map_after_conversion(image, interpretation)
      end
    end
  end

  # An image in CMYK is always converted by a profile, which does not fit the
  # result.
  defp convert_by_profile?(image, interpretation) do
    if cmyk_interpretation?(image) do
      interpretation != :VIPS_INTERPRETATION_CMYK
    else
      ICCProfile.required?(image)
    end
  end

  # Converts without the gain map rule, for round trips that return the image
  # to its own colorspace and so keep its gain map valid.
  defp convert_colorspace(%Vimage{} = image, colorspace) do
    validated = Interpretation.validate_interpretation(colorspace)

    with {:ok, interpretation} <- Image.Error.put_operation(validated, :with_colorspace) do
      Operation.colourspace(image, interpretation)
    end
  end

  # A gain map is relative to the colours of the image it was made for, so a
  # conversion to another colorspace removes it. A conversion to the image's
  # own colorspace changes nothing and keeps it.
  defp gain_map_after_conversion(result, image, interpretation) do
    if Vimage.interpretation(image) == interpretation do
      result
    else
      GainMap.drop(result)
    end
  end

  @doc """
  Converts an image to the colourspace defined by an ICC
  profile.

  Use this when you need a colour conversion driven by a
  specific ICC profile (Adobe RGB, ProPhoto, a custom monitor
  profile, …) rather than the named libvips interpretations
  exposed by `to_colorspace/2`.

  Internally this delegates to `Vix.Vips.Operation.icc_transform/3`,
  which performs a profile-aware conversion. To or from CMYK it uses
  the slower `Vix.Vips.Operation.icc_import/2` and
  `Vix.Vips.Operation.icc_export/2`, which give more exact colors.
  When the source image carries an embedded ICC profile, libvips uses it as
  the input; otherwise pass `:input_profile` explicitly.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `output_profile` is one of the built-in atoms (`:srgb`,
    `:cmyk`, `:p3`, `:adobe_rgb`, `:apple_rgb`) **or** a path to an
    `.icc` file. `:adobe_rgb` and `:apple_rgb` are compatible with
    Adobe RGB (1998) and Apple's Generic RGB. Validated by
    `Image.ICCProfile.known?/1`.

  * `options` is a keyword list of options.

  ### Options

  * `:input_profile` overrides the source profile. Same shape
    as `output_profile`. Default: use the embedded profile, or
    sRGB if there isn't one.

  * `:intent` is the rendering intent. One of
    `:relative` (default), `:perceptual`, `:saturation`,
    `:absolute`.

  * `:depth` is the output bit depth. `8` (default) or `16`.

  ### Notes

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  * From a CMYK image with the `:perceptual` or `:saturation`
    intent, the darkest colors (about 86% black ink or more) can
    differ from a one-step littleCMS conversion by up to about 17
    of 255 levels, a little more than `Vix.Vips.Operation.icc_transform/3`
    gives for some profiles. Every other color comes closer to
    littleCMS than `icc_transform/3` would.

  ### Returns

  * `{:ok, image_in_target_profile}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> {:ok, _adobe} = Image.to_colorspace(image, :adobe_rgb, intent: :perceptual)

  """
  @doc subject: "Color"
  @doc since: "0.67.0"

  @spec to_colorspace(Vimage.t(), Image.ICCProfile.t(), keyword()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def to_colorspace(%Vimage{} = image, output_profile, options) when is_list(options) do
    intent_map = %{
      relative: :VIPS_INTENT_RELATIVE,
      perceptual: :VIPS_INTENT_PERCEPTUAL,
      saturation: :VIPS_INTENT_SATURATION,
      absolute: :VIPS_INTENT_ABSOLUTE
    }

    intent_atom = Keyword.get(options, :intent, :relative)
    depth = Keyword.get(options, :depth, 8)
    input_profile = Keyword.get(options, :input_profile)

    cond do
      not Image.ICCProfile.known?(output_profile) ->
        {:error,
         %Image.Error{
           message: "Unknown ICC output profile: #{inspect(output_profile)}",
           reason: :unknown_icc_profile,
           operation: :to_colorspace,
           value: output_profile
         }}

      not is_map_key(intent_map, intent_atom) ->
        {:error,
         %Image.Error{
           message:
             "Unknown intent #{inspect(intent_atom)}; valid: #{inspect(Map.keys(intent_map))}",
           reason: :invalid_option,
           operation: :to_colorspace,
           value: {:intent, intent_atom}
         }}

      depth not in [8, 16] ->
        {:error,
         %Image.Error{
           message: ":depth must be 8 or 16",
           reason: :invalid_option,
           operation: :to_colorspace,
           value: {:depth, depth}
         }}

      true ->
        import_options =
          maybe_put_input_profile([intent: Map.fetch!(intent_map, intent_atom)], input_profile)

        # An ICC transform changes the gamut the gain map's per-channel gains
        # were made for, so the gain map is removed.
        image
        |> transform_by_profile(output_profile, import_options, depth)
        |> GainMap.drop()
    end
  end

  # littleCMS, which libvips converts with, replaces the table of a CMYK
  # profile by a coarser one when it converts in one step, and is then up to 30
  # of 255 levels off. By way of Lab the result is within about 3 levels for an
  # ordinary profile. Between RGB and grey profiles one step gives the same
  # colors, several times faster.
  defp transform_by_profile(image, output_profile, import_options, depth) do
    intent = Keyword.fetch!(import_options, :intent)
    profile = ICCProfile.vips_profile(output_profile)

    if cmyk_interpretation?(image) or ICCProfile.cmyk?(output_profile) do
      with {:ok, lab} <- Operation.icc_import(image, [pcs: :VIPS_PCS_LAB] ++ import_options) do
        Operation.icc_export(lab,
          pcs: :VIPS_PCS_LAB,
          intent: intent,
          depth: depth,
          "output-profile": profile
        )
      end
    else
      Operation.icc_transform(image, profile, [depth: depth] ++ import_options)
    end
  end

  defp cmyk_interpretation?(image) do
    Vimage.interpretation(image) == :VIPS_INTERPRETATION_CMYK
  end

  defp maybe_put_input_profile(options, nil) do
    options
  end

  defp maybe_put_input_profile(options, profile) do
    if ICCProfile.known?(profile) do
      Keyword.put(options, :"input-profile", ICCProfile.vips_profile(profile))
    else
      options
    end
  end

  @doc """
  Converts an image to the given colorspace returning
  an image or raising an exception.

  Available colorspaces are returned from
  `Image.Interpretation.known_interpretations/0`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `colorspace` is any known colorspace. See
    `Image.Interpretation.known_interpretations/0`
    for a list of the known colorspaces.

  ### Returns

  * `image_in_new_colorspace`, or

  * raises an exception.

  ### Example

      Image.to_colorspace!(image, :bw)

  """
  @doc subject: "Color"

  @spec to_colorspace!(Vimage.t(), Interpretation.t()) ::
          Vimage.t() | no_return()

  def to_colorspace!(%Vimage{} = image, colorspace) do
    case to_colorspace(image, colorspace) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Convert image to polar coordinates.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear` (the default), `:bicubic`,
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Mapim.interpolate/0` for more information
    about the available options.

  * `:background` defines the color of pixels whose mapped coordinates
    fall outside the source image. This can be specified as a single
    integer applied to all bands, or a list of integers representing
    the color for each band. The color can also be supplied as a CSS
    color name as a string or atom (for example `:misty_rose`), a hex
    string, or `:average`. Wrap it as `{color, opacity: o}` for a
    transparent or semi-transparent fill. See
    `Image.Pixel.to_pixel/2` for the full range of accepted color
    forms.

    If omitted, `libvips`' native all-zeros fill is used: transparent
    for images with an alpha band, black otherwise.

  ## Transparent backgrounds

  An alpha band passes through the transformation. A partially
  transparent `:background` is reproduced exactly. The one exception
  is a *fully* transparent fill (`opacity: 0`) with non-zero color bands:
  color cannot be recovered from under zero alpha, so it is rendered as
  transparent black rather than the declared color.

  ### Notes

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, image_in_polar_coordinates}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, polar} = Image.to_polar_coordinates(image)
      iex> Image.shape(polar)
      {10, 10, 3}

  """
  @doc subject: "Operation"

  @spec to_polar_coordinates(Vimage.t(), Options.Mapim.background_options()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def to_polar_coordinates(%Vimage{} = image, options \\ []) do
    use Image.Math

    validated = Options.Mapim.validate_options(image, options, [:interpolate, :background])

    with {:ok, options} <- Image.Error.put_operation(validated, :to_polar_coordinates) do
      width = width(image)
      height = height(image)
      scale = Kernel./(min(width, height), width)

      with {:ok, xyz} <- Operation.xyz(width, height),
           {:ok, index} <- Complex.polar((xyz - [width / 2.0, height / 2.0]) * 2.0 / scale) do
        mapim(image, index * [1.0, height / 360.0], options)
      end
    end
  end

  @doc """
  Convert image to polar coordinates returning
  an image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See
    `Image.to_polar_coordinates/2`.

  ### Returns

  * `image_in_polar_coordinates`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> polar = Image.to_polar_coordinates!(image)
      iex> Image.shape(polar)
      {10, 10, 3}

  """
  @doc subject: "Operation"

  @spec to_polar_coordinates!(Vimage.t(), Options.Mapim.background_options()) ::
          Vimage.t() | no_return()
  def to_polar_coordinates!(%Vimage{} = image, options \\ []) do
    case to_polar_coordinates(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Convert image to rectangular coordinates.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear` (the default), `:bicubic`,
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Mapim.interpolate/0` for more information
    about the available options.

  ## Notes

  Interpolation samples immediately outside the source are clamped
  to the nearest source pixel.

  ### Notes

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, image_in_rectangular_coordinates}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> polar = Image.to_polar_coordinates!(image)
      iex> {:ok, rectangular} = Image.to_rectangular_coordinates(polar)
      iex> Image.shape(rectangular)
      {10, 10, 3}

  """
  @doc subject: "Operation"

  @spec to_rectangular_coordinates(Vimage.t(), Options.Mapim.interpolate_options()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def to_rectangular_coordinates(%Vimage{} = image, options \\ []) do
    use Image.Math

    validated = Options.Mapim.validate_options(image, options, [:interpolate])

    with {:ok, options} <- Image.Error.put_operation(validated, :to_rectangular_coordinates) do
      width = width(image)
      height = height(image)
      scale = Kernel./(min(width, height), width)

      with {:ok, xyz} <- Operation.xyz(width, height),
           {:ok, index} <- Complex.rectangular(xyz * [1.0, 360.0 / height]) do
        index = index * scale / 2.0 + [width / 2.0, height / 2.0]
        mapim(image, index, Keyword.put(options, :extend, :VIPS_EXTEND_COPY))
      end
    end
  end

  @doc """
  Convert image to rectangular coordinates
  returning an image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See
    `Image.to_rectangular_coordinates/2`.

  ### Returns

  * `image_in_rectangular_coordinates`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> polar = Image.to_polar_coordinates!(image)
      iex> rectangular = Image.to_rectangular_coordinates!(polar)
      iex> Image.shape(rectangular)
      {10, 10, 3}

  """
  @doc subject: "Operation"

  @spec to_rectangular_coordinates!(Vimage.t(), Options.Mapim.interpolate_options()) ::
          Vimage.t() | no_return()
  def to_rectangular_coordinates!(%Vimage{} = image, options \\ []) do
    case to_rectangular_coordinates(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Apply a percentage adjustment to an image's brightness
  (luminance).

  The image is converted to the [LCh color space](https://en.wikipedia.org/wiki/HCL_color_space),
  multiplies the luminance band by the provided float percentage and converts
  the image back to its original color space.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `brightness` is any float greater than `0.0`. A number less
    than `1.0` means reduce brightness. A number greater than `1.0`
    means increas brightness.

  ### Returns

  * `{:ok, adjusted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _brighter_image} = Image.brightness(image, 1.5)

  """
  @doc since: "0.34.0"
  @doc subject: "Basic Adjustments"

  @spec brightness(image :: Vimage.t(), brightness :: float()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def brightness(%Vimage{} = image, brightness) when is_multiplier(brightness) do
    without_alpha_band(image, fn image ->
      with_colorspace(image, :lch, fn i ->
        Image.Math.multiply(i, [brightness, 1.0, 1.0])
      end)
    end)
  end

  def brightness(%Vimage{} = _image, brightness) do
    invalid_argument(
      :brightness,
      "brightness",
      brightness,
      "a number greater than or equal to 0"
    )
  end

  @doc """
  Apply a percentage adjustment to an image's brightness
  (luminance) or raises an exception.

  The image is converted to the [LCh color space](https://en.wikipedia.org/wiki/HCL_color_space),
  multiplies the luminance band by the provided float percentage and converts
  the image back to its original color space.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `brightness` is any float greater than `0.0`. A number less
    than `1.0` means reduce brightness. A number greater than `1.0`
    means increas brightness.

  ### Returns

  * `adjusted_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> _brighter_image = Image.brightness!(image, 1.5)

  """
  @doc since: "0.34.0"
  @doc subject: "Basic Adjustments"

  @spec brightness!(image :: Vimage.t(), brightness :: float()) :: Vimage.t() | no_return()
  def brightness!(%Vimage{} = image, brightness) do
    case brightness(image, brightness) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Apply a percentage adjustment to an image's contrast.

  This is a simple implementation that applies a linear
  function to the image. In most cases, `Image.apply_tone_curve/2`
  should be preferred for making constrast adjustments.

  Small increments can have a dramatic affect on the image;
  contrast in the range of approximately `0.5` to `1.5` are
  likely to meet most requirement.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `contrast` is any float greater than `0.0`. A number less
    than `1.0` means reduce contrast. A number greater than `1.0`
    means increase contrast.

  ### Returns

  * `{:ok, adjusted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _image_with_more_contrast} = Image.contrast(image, 1.2)

  """

  # Implementation is based upon
  # https://stackoverflow.com/questions/73601395/adjusting-contrast-in-vips-the-same-way-as-the-matching-css-filter

  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec contrast(image :: Vimage.t(), contrast :: float()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def contrast(%Vimage{} = image, contrast) when is_multiplier(contrast) do
    use Image.Math

    without_alpha_band(image, fn image ->
      with_colorspace(image, :scrgb, fn scrgb ->
        {:ok, scrgb * contrast - (0.5 * contrast - 0.5)}
      end)
    end)
  end

  def contrast(%Vimage{} = _image, contrast) do
    message =
      "Invalid contrast value. Contrast must be a number greater than or equal to 0. " <>
        "Found #{inspect(contrast)}"

    {:error,
     %Image.Error{
       reason: :invalid_argument,
       operation: :contrast,
       value: contrast,
       message: message
     }}
  end

  @doc """
  Apply a percentage adjustment to an image's contrast or
  raises and exception.

  This is a simple implementation that applies a linear
  function to the image. In most cases, `Image.apply_tone_curve/2`
  should be preferred for making constrast adjustments.

  Small increments can have a dramatic affect on the image;
  contrast in the range of approximately `0.5` to `1.5` are
  likely to meet most requirement.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `contrast` is any float greater than `0.0`. A number less
    than `1.0` means reduce contrast. A number greater than `1.0`
    means increase contrast.

  ### Returns

  * `adjusted_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> _image_with_more_contrast = Image.contrast!(image, 1.2)

  """
  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec contrast!(image :: Vimage.t(), contrast :: number()) :: Vimage.t() | no_return()
  def contrast!(%Vimage{} = image, contrast) do
    case contrast(image, contrast) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Inverts an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, inverted_image}`, or

  * `{:error, reason}`.

  ### Notes

  * For unsigned formats, this operation calculates
    `(max_value - pixel_value)`, eg. `(255 - pixel_value)` for
    typical 8-bit sRGB images.

  * For signed and float formats, this operation calculates
    `(-1 * pixel_value)`.

  * For complex images, only the real part is inverted.

  ### Example

      iex> image = Image.new!(3, 3, color: [10, 20, 30])
      iex> {:ok, inverted} = Image.invert(image)
      iex> Image.get_pixel(inverted, 1, 1)
      {:ok, [245, 235, 225]}

  """
  @doc since: "0.42.0"
  @doc subject: "Basic Adjustments"

  @spec invert(image :: Vimage.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def invert(%Vimage{} = image) do
    Operation.invert(image)
  end

  @doc """
  Inverts an image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `inverted_image`, or

  * raises an exception.

  ### Notes

  * For unsigned formats, this operation calculates
    `(max_value - pixel_value)`, eg. `(255 - pixel_value)` for
    typical 8-bit sRGB images.

  * For signed and float formats, this operation calculates
    `(-1 * pixel_value)`.

  * For complex images, only the real part is inverted.

  ### Example

      iex> image = Image.new!(3, 3, color: [10, 20, 30])
      iex> inverted = Image.invert!(image)
      iex> Image.get_pixel!(inverted, 1, 1)
      [245, 235, 225]

  """
  @doc since: "0.42.0"
  @doc subject: "Basic Adjustments"

  @spec invert!(image :: Vimage.t()) :: Vimage.t() | no_return()
  def invert!(%Vimage{} = image) do
    case invert(image) do
      {:ok, inverted} -> inverted
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Transforms an image using brightness, saturation,
  hue rotation, and lightness.

  Brightness and lightness both operate on luminance,
  with the difference being that brightness is multiplicative
  whereas lightness is additive.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:brightness` is any float greater than `0.0`. A number less
    than `1.0` means reduce brightness. A number greater than `1.0`
    means increas brightness.  The default is `1.0` meaning no
    brightness adjustment.

  * `:lightness` is any float. This value is added to the luminance
    of an image. This is different to `:brightness` which is *multuplied*
    by the luminance. The default is `0.0` meaning no lightness
    adjustment.

  * `:saturation` is any number that is `0.0` or greater. A number
    less than `1.0` means reduce saturation and `0.0` gives a grey
    image. A number greater than `1.0` means increase saturation.
    The default is `1.0` meaning no saturation adjustment.

  * `:hue` is an integer angle in degrees added to the hue. This is often
    referred to as the *hug angle* and the operation as adjusting
    the *hue rotation*. The value should typically be in the range `0..360`.
    The default is `0` meaning no hue adjustment.

  ### Returns

  * `{:ok, modulated_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, modulated} = Image.modulate(image, brightness: 1.2, saturation: 0.8)
      iex> Image.shape(modulated)
      {10, 10, 3}

  """
  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec modulate(image :: Vimage.t(), options :: Options.Modulate.modulate_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def modulate(%Vimage{} = image, options \\ []) do
    with {:ok, options} <- Options.Modulate.validate_options(options) do
      without_alpha_band(image, fn image ->
        with_saturation(image, options.saturation, fn image ->
          multipliers = [options.brightness, options.saturation, 1.0]
          addends = [options.lightness, 0.0, options.hue]
          Operation.linear(image, multipliers, addends)
        end)
      end)
    end
  end

  @doc """
  Transforms an image using brightness, saturation,
  hue rotation, and lightness or raises an exception.

  Brightness and lightness both operate on luminance,
  with the difference being that brightness is multiplicative
  whereas lightness is additive.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:brightness` is any float greater than `0.0`. A number less
    than `1.0` means reduce brightness. A number greater than `1.0`
    means increas brightness.  The default is `1.0` meaning no
    brightness adjustment.

  * `:lightness` is any float. This value is added to the luminance
    of an image. This is different to `:brightness` which is *multuplied*
    by the luminance. The default is `0.0` meaning no lightness
    adjustment.

  * `:saturation` is any number that is `0.0` or greater. A number
    less than `1.0` means reduce saturation and `0.0` gives a grey
    image. A number greater than `1.0` means increase saturation.
    The default is `1.0` meaning no saturation adjustment.

  * `:hue` is an integer angle in degrees added to the hue. This is often
    referred to as the *hug angle* and the operation as adjusting
    the *hue rotation*. The value should typically be in the range `0..360`.
    The default is `0` meaning no hue adjustment.

  ### Returns

  * `modulated_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> modulated = Image.modulate!(image, brightness: 1.2, saturation: 0.8)
      iex> Image.shape(modulated)
      {10, 10, 3}

  """
  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec modulate!(image :: Vimage.t(), options :: Options.Modulate.modulate_options()) ::
          Vimage.t() | no_return()

  def modulate!(%Vimage{} = image, options \\ []) do
    case modulate(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Adds a radial vignette to an image, darkening the corners
  smoothly relative to the centre.

  This is the photographic forward of the lens-vignetting
  correction implemented by `Image.LensCorrection.vignette_correction/4`
  in the `:image_lens_correction` package: this function multiplies
  pixel values by the lensfun "pa" model

      Cd = Cs * (1 + k1*r² + k2*r⁴ + k3*r⁶)

  where `r = 0` at the image centre and `r = 1` at the corner.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:strength` is a number controlling how dark the corners become.
    `0.0` is no vignette; `1.0` darkens the corners almost to black;
    negative values brighten the corners (an inverse vignette).
    The default is `#{Image.Options.Vignette.default_strength()}`.
    Ignored if any of `:k1`, `:k2`, `:k3` is supplied.

  * `:k1`, `:k2`, `:k3` are the polynomial coefficients of the
    lensfun "pa" vignetting model. Supply these for full control —
    typically with negative values for darkening (and positive
    values for brightening). When any of these is supplied, the
    `:strength` shortcut is ignored and any unsupplied coefficient
    defaults to `0.0`.

  ### Returns

  * `{:ok, vignetted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, _} = Image.vignette(image)
      iex> {:ok, _} = Image.vignette(image, strength: 0.8)
      iex> {:ok, _} = Image.vignette(image, k1: -0.4, k2: 0.1, k3: -0.05)

  """
  @doc subject: "Operation", since: "0.67.0"

  @spec vignette(image :: Vimage.t(), options :: Options.Vignette.vignette_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def vignette(%Vimage{} = image, options \\ []) do
    use Image.Math

    format = Image.band_format(image)
    width = Image.width(image)
    height = Image.height(image)

    centre_x = (width - 1) / 2.0
    centre_y = (height - 1) / 2.0
    radius = :math.sqrt(centre_x * centre_x + centre_y * centre_y)

    # The only pixel of a 1x1 image is at the centre, where the distance is
    # 0 whatever it is divided by, so 1.0 stands in for a zero radius.
    corner_radius =
      if radius > 0 do
        radius
      else
        1.0
      end

    with {:ok, options} <- Options.Vignette.validate_options(options),
         {:ok, xyz} <- Operation.xyz(width, height),
         {:ok, polar} <- Image.Complex.polar(xyz - [centre_x, centre_y]) do
      r = polar[0] / corner_radius

      r2 = r ** 2
      r4 = r2 ** 2
      r6 = r4 * r2

      multiplier = 1.0 + options.k1 * r2 + options.k2 * r4 + options.k3 * r6
      Image.cast(image * multiplier, format)
    end
  end

  @doc """
  Adds a radial vignette to an image, darkening the corners
  smoothly relative to the centre, or raises an exception.

  See `vignette/2` for the supported options.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Returns

  * `vignetted_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> vignetted = Image.vignette!(image, strength: 0.8)
      iex> Image.shape(vignetted) == Image.shape(image)
      true

  """
  @doc subject: "Operation", since: "0.67.0"

  @spec vignette!(image :: Vimage.t(), options :: Options.Vignette.vignette_options()) ::
          Vimage.t() | no_return()

  def vignette!(%Vimage{} = image, options \\ []) do
    case vignette(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Equalizes the histogram of an image.

  Equalization is the process of expanding the
  tone range of an image by stretching the darkest
  tones towards black and the lightest tones towards
  white. As a result, equalization affects overall
  image contrast.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `bands` determines which bands are equalized. The
    value may be one of:

    * `:all` (default) means that all bands are equalized
      such that the darkest tones are expanded to black and the
      lightest tones are expanded to white.

    * `:each` means that each band is equalized individually
      such that each band is expanded to fill the range
      between the #{@level_trim_percent}% and #{100 - @level_trim_percent}%
      percentiles of the available tone range. Since
      each band is equalized separately there may be some
      color shifts detected.

    * `:luminance` means that only the luminance band is
      equalized to fill between 1% and 99% of the tone range.
      The image is converted to the `:lab` color space, the
      `l` band is equalized and the image is converted back to
      its original color space.

  ### Returns

  * `{:ok, adjusted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> {:ok, equalized} = Image.equalize(image)
      iex> Image.shape(equalized)
      {1000, 542, 3}

  """
  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec equalize(image :: Vimage.t(), bands :: Options.Equalize.equalize_option()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def equalize(image, bands \\ :all)

  def equalize(%Vimage{} = image, :all) do
    without_alpha_band(image, fn image ->
      Operation.hist_equal(image)
    end)
  end

  def equalize(%Vimage{} = image, :each) do
    use Image.Math

    without_alpha_band(image, fn image ->
      with_colorspace(image, :srgb, fn image ->
        with {:ok, histogram} <- Operation.hist_find(image),
             bands = split_bands(histogram),
             {:ok, low} <- band_levels(bands, @level_trim_percent),
             {:ok, high} <- band_levels(bands, 100 - @level_trim_percent) do
          {offsets, scales} =
            low
            |> Enum.zip_with(high, &level_stretch/2)
            |> Enum.unzip()

          scaled = (image - offsets) * scales

          Operation.cast(scaled, Vix.Vips.Image.format(image))
        end
      end)
    end)
  end

  def equalize(%Vimage{} = image, :luminance) do
    without_alpha_band(image, fn image ->
      with_colorspace(image, :lab, &equalize_luminance/1)
    end)
  end

  def equalize(%Vimage{} = _image, bands) do
    message =
      "Invalid bands parameter. Valid parameters are :all, :each and :luminance. " <>
        "Found #{inspect(bands)}."

    {:error,
     %Image.Error{reason: :invalid_argument, operation: :equalize, value: bands, message: message}}
  end

  defp equalize_luminance(lab_image) do
    luminance = lab_image[0]

    with {:ok, min} <- Operation.percent(luminance, @min_luminance),
         {:ok, max} <- Operation.percent(luminance, @max_luminance) do
      normalize_if_possible(lab_image, luminance, min, max)
    end
  end

  # The level of each band below which `percentage` percent of its pixels fall.
  defp band_levels(bands, percentage) do
    with {:ok, levels} <-
           Enum.reduce_while(bands, {:ok, []}, &collect_band_level(&1, &2, percentage)) do
      {:ok, Enum.reverse(levels)}
    end
  end

  defp collect_band_level(band, {:ok, levels}, percentage) do
    case level_percent(band, percentage) do
      {:ok, level} -> {:cont, {:ok, [level | levels]}}
      error -> {:halt, error}
    end
  end

  defp level_percent(hist, percentage) do
    use Image.Math

    with {:ok, cumulative} <- Operation.hist_cum(hist),
         {:ok, {pixels, _position}} <- Operation.max(cumulative),
         {:ok, {_c, r}} <- Operation.profile(cumulative > pixels * percentage / 100) do
      Operation.avg(r)
    end
  end

  # What to subtract from a band and then multiply it by, to stretch it from
  # `low` and `high` to the full range. A band of one level stays as it is.
  defp level_stretch(level, level) do
    {0.0, 1.0}
  end

  defp level_stretch(low, high) do
    {low, 255.0 / (high - low)}
  end

  # The levels are whole numbers, so an image of one lightness can have two of
  # them, one apart. It has nothing to stretch.
  defp normalize_if_possible(lab_image, luminance, min, max) when abs(max - min) > 1 do
    f = 100.0 / (max - min)
    a = -(min * f)

    with {:ok, normalized} <- Operation.linear(luminance, [f], [a]) do
      bandjoin(normalized, lab_image[1..2])
    end
  end

  defp normalize_if_possible(lab_image, _luminance, _min, _max) do
    {:ok, lab_image}
  end

  @doc """
  Apply a global contrast adjustment to an image
  or raises an exception.

  Equalization is the process of expanding the
  tone range of an image by stretching the darkest
  tones towards black and the lightest tones towards
  white. As a result, equalization affects overall
  image contrast.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `bands` determines which bands are equalized. The
    value may be one of:

    * `:all` (default) means that all bands are equalized
      such that the darkest tones are expanded to black and the
      lightest tones are expanded to white.

    * `:each` means that each band is equalized individually
      such that each band is expanded to fill the range
      between the #{@level_trim_percent}% and #{100 - @level_trim_percent}%
      percentiles of the available tone range. Since
      each band is equalized separately there may be some
      color shifts detected.

    * `:luminance` means that only the luminance band is
      equalized to fill between 1% and 99% of the tone range.
      The image is converted to the `:lab` color space, the
      `l` band is equalized and the image is converted back to
      its original color space.

  ### Returns

  * `adjusted_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> equalized = Image.equalize!(image, :luminance)
      iex> Image.shape(equalized)
      {1000, 542, 3}

  """
  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec equalize!(image :: Vimage.t(), bands :: Options.Equalize.equalize_option()) ::
          Vimage.t() | no_return()

  def equalize!(%Vimage{} = image, bands \\ :all) do
    case equalize(image, bands) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Applies a content-aware automatic enhancement to an image.

  This is a sensible-defaults stack of three operations
  intended to mimic the behaviour of CDN-style "improve" /
  "auto-enhance" calls (Cloudinary `e_improve`, imgix
  `auto=enhance`, ImageKit `e-retouch`):

  1. **Luminance equalisation** via `equalize/2` with `:luminance`
     mode — stretches the tone range so the darkest pixel
     becomes black and the brightest becomes white.

  2. **Mild saturation boost** via `saturation/2 * 1.1` — adds
     a small amount of vibrance to compensate for the
     desaturating effect of luminance equalisation on
     low-contrast inputs.

  3. **Mild sharpening** via `sharpen/2` with a small sigma —
     adds perceived clarity without ringing.

  The hosted CDN equivalents are content-aware ML models that
  this function does not attempt to replicate byte-for-byte;
  results are visually similar but not identical.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:saturation` is the saturation multiplier applied after
    luminance equalisation. Default `1.1`. Pass `1.0` to skip
    the saturation step.

  * `:sharpen_sigma` is the libvips Gaussian sigma used for
    the final sharpen. Default `0.5`. Pass `0.0` to skip the
    sharpen step.

  ### Notes

  * The result is computed into memory, because a few enhancements
    in a row would otherwise stop the VM. See the
    [Performance](performance.md#pipeline-depth) guide.

  * An image that can be read only once, such as a `thumbnail/3` of
    a path, cannot be used again after it is enhanced. Give it to
    `copy_memory/1` first to use it again.

  ### Returns

  * `{:ok, enhanced_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> {:ok, _enhanced} = Image.enhance(image)

  """
  @doc since: "0.67.0"
  @doc subject: "Operation"

  @spec enhance(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def enhance(%Vimage{} = image, options \\ []) do
    saturation_mult = Keyword.get(options, :saturation, 1.1)
    sharpen_sigma = Keyword.get(options, :sharpen_sigma, 0.5)

    with {:ok, image} <- repeatable(image),
         {:ok, equalised} <- equalize(image, :luminance),
         {:ok, saturated} <- maybe_saturation(equalised, saturation_mult),
         {:ok, final} <- maybe_sharpen(saturated, sharpen_sigma) do
      copy_memory(final)
    end
  end

  @doc """
  Applies a content-aware automatic enhancement to an image,
  or raises on error. See `enhance/2` for argument and option
  documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See `enhance/2`
    for the options.

  ### Returns

  * `enhanced_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> enhanced = Image.enhance!(image)
      iex> Image.shape(enhanced)
      {1000, 542, 3}

  """
  @doc since: "0.67.0"
  @doc subject: "Operation"

  @spec enhance!(image :: Vimage.t(), options :: Keyword.t()) :: Vimage.t() | no_return()
  def enhance!(%Vimage{} = image, options \\ []) do
    case enhance(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  defp maybe_saturation(image, mult) when mult == 1.0 do
    {:ok, image}
  end

  defp maybe_saturation(image, mult) do
    saturation(image, mult)
  end

  defp maybe_sharpen(image, sigma) when sigma in [0, +0.0] do
    {:ok, image}
  end

  defp maybe_sharpen(image, sigma) do
    sharpen(image, sigma: sigma)
  end

  @doc """
  Applies a tone curve to an image.

  A [tone curve](https://en.wikipedia.org/wiki/Curve_(tonality))
  is typically used to affect overall image contrast. It
  is a function to adjust brightness and contrast by controlling the
  input-output density curve for each band of an image.

  The curve is applied to each band of an 8-bit or 16-bit RGB or
  greyscale image. An image in any other colour space or band format
  is converted to 16-bit sRGB, curved and converted back. Alpha bands
  are preserved.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:black_point` is an integer between `0`
    (the default) and `100` indicating the darkest
    and most dense black area of the image will
    lie in the overall range of the image.

  * `:white_point` is an integer between `0`
    and `100` (the default) indicating the lightest
    area of the image will lie in the overall range
    of the image.

  * `:shadow_point` is the point on the tone curve
    around which the shadow values are tone mapped. The
    value is between `0.0` and `1.0`. The default is
    `0.2`.

  * `:mid_point` is the point on the tone curve
    around which the mid tone values are tone mapped. The
    value is between `0.0` and `1.0`. The default is
    `0.5`.

  * `:highlight_point` is the point on the tone curve
    around which the highlight values are tone mapped. The
    value is between `0.0` and `1.0`. The default is
    `0.8`.

  * `:shadows` indicates by how much the shadows should be
    adjusted. The value is in the range `-30` to `30`.
    The default is `0`.

  * `:mid_points` indicates by how much the mid tones should be
    adjusted. The value is in the range `-30` to `30`.
    The default is `0`.

  * `:highlights` indicates by how much the highlights should be
    adjusted. The value is in the range `-30` to `30`.
    The default is `0`.

  ### Returns

  * `{:ok, tone_mapped_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: [50, 100, 150])
      iex> {:ok, tone_mapped} = Image.apply_tone_curve(image)
      iex> Image.shape(tone_mapped)
      {10, 10, 3}

  """
  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec apply_tone_curve(image :: Vimage.t(), options :: Options.ToneCurve.tone_curve_options()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def apply_tone_curve(%Vimage{} = image, options \\ []) do
    without_alpha_band(image, fn image ->
      if tone_encoded?(image) do
        map_tone_curve(image, options)
      else
        with_colorspace(image, :rgb16, &map_tone_curve(&1, options))
      end
    end)
  end

  @doc """
  Applies a tone curve to an image or raises
  an exception.

  A [tone curve](https://en.wikipedia.org/wiki/Curve_(tonality))
  is typically used to affect overall image contrast. It
  is a function to adjust brightness and contrast by controlling the
  input-output density curve for each band of an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:black_point` is an integer between `0`
    (the default) and `100` indicating the darkest
    and most dense black area of the image will
    lie in the overall range of the image.

  * `:white_point` is an integer between `0`
    and `100` (the default) indicating the lightest
    area of the image will lie in the overall range
    of the image.

  * `:shadow_point` is the point on the tone curve
    around which the shadow values are tone mapped. The
    value is between `0.0` and `1.0`. The default is
    `0.2`.

  * `:mid_point` is the point on the tone curve
    around which the mid tone values are tone mapped. The
    value is between `0.0` and `1.0`. The default is
    `0.5`.

  * `:highlight_point` is the point on the tone curve
    around which the highlight values are tone mapped. The
    value is between `0.0` and `1.0`. The default is
    `0.8`.

  * `:shadows` indicates by how much the shadows should be
    adjusted. The value is in the range `-30` to `30`.
    The default is `0`.

  * `:mid_points` indicates by how much the mid tones should be
    adjusted. The value is in the range `-30` to `30`.
    The default is `0`.

  * `:highlights` indicates by how much the highlights should be
    adjusted. The value is in the range `-30` to `30`.
    The default is `0`.

  ### Returns

  * `tone_mapped_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: [50, 100, 150])
      iex> tone_mapped = Image.apply_tone_curve!(image, black_point: 10)
      iex> Image.shape(tone_mapped)
      {10, 10, 3}

  """
  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec apply_tone_curve!(image :: Vimage.t(), options :: Options.ToneCurve.tone_curve_options()) ::
          Vimage.t() | no_return()

  def apply_tone_curve!(%Vimage{} = image, options \\ []) do
    case apply_tone_curve(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # A tone curve is a lookup table indexed by pixel value, so it applies
  # directly only to unsigned integer bands that each hold a tone: RGB and
  # grey. Any other image (float, signed, or bands such as Lab chroma, HSV
  # hue or CMYK ink) is curved in 16-bit RGB and converted back.
  defp tone_encoded?(image) do
    colorspace(image) in [:srgb, :rgb, :rgb16, :bw, :grey16, :multiband] and
      band_format(image) in [{:u, 8}, {:u, 16}]
  end

  defp map_tone_curve(image, options) do
    with {:ok, lut} <- tone_curve(image, options) do
      Operation.maplut(image, lut)
    end
  end

  defp tone_curve(%Vimage{} = image, options) do
    {_min, max} = range(image)

    with {:ok, options} <- Options.ToneCurve.validate_options(options),
         {:ok, lut} <-
           Operation.tonelut(
             Lb: options.black_point,
             Lw: options.white_point,
             Ps: options.shadow_point,
             Pm: options.mid_point,
             Ph: options.highlight_point,
             S: options.shadows,
             M: options.mid_points,
             H: options.highlights,
             "in-max": max,
             "out-max": max
           ) do
      cast(lut, band_format(image))
    end
  end

  @doc """
  Apply a local contrast adjustment to an image.

  This function applies a [Constrast Limited Adaptive histogram equalization (CLAHE)](https://en.wikipedia.org/wiki/Adaptive_histogram_equalization#Contrast_Limited_AHE)
  to improve contrast in images. It differs from ordinary histogram
  equalization in the respect that the adaptive method computes several
  histograms, each corresponding to a distinct section of the image, and
  uses them to redistribute the lightness values of the image.

  It is therefore suitable for improving the local contrast and
  enhancing the definitions of edges in each region of an image,
  hence the name of the function.

  Only lightness is adjusted, so colours keep their hue and chroma.
  The image is converted to Lab, its lightness is equalized at 8-bit
  precision and the image is converted back, so an image in any
  colour space and band format can be adjusted. Alpha bands are
  preserved.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:window_size` is an integer indicating the size of
    the window (in pixels) into the image in which the contrast adjustment
    is calculated. The default is `3`.

  * `:max_slope` is the integral level of brightening, between 0 and
    100, where 0 (the default) disables contrast limiting.

  ### Returns

  * `{:ok, adjusted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> {:ok, adjusted} = Image.local_contrast(image)
      iex> Image.shape(adjusted) == Image.shape(image)
      true

  """
  @doc since: "0.35.0"
  @doc subject: "Basic Adjustments"

  @spec local_contrast(
          image :: Vimage.t(),
          options :: Options.LocalContrast.local_contrast_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def local_contrast(%Vimage{} = image, options \\ []) do
    with {:ok, options} <- Options.LocalContrast.validate_options(options) do
      without_alpha_band(image, fn image ->
        with_colorspace(image, :lab, &local_contrast_lightness(&1, options))
      end)
    end
  end

  @doc """
  Apply a local contrast adjustment to an image
  or raises an exception.

  This function applies a [Constrast Limited Adaptive histogram equalization (CLAHE)](https://en.wikipedia.org/wiki/Adaptive_histogram_equalization#Contrast_Limited_AHE)
  to improve contrast in images. It differs from ordinary histogram
  equalization in the respect that the adaptive method computes several
  histograms, each corresponding to a distinct section of the image, and
  uses them to redistribute the lightness values of the image.

  It is therefore suitable for improving the local contrast and
  enhancing the definitions of edges in each region of an image,
  hence the name of the function.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:window_size` is an integer indicating the size of
    the window (in pixels) into the image in which the contrast adjustment
    is calculated. The default is `3`.

  * `:max_slope` is the integral level of brightening, between 0 and
    100, where 0 (the default) disables contrast limiting.

  ### Returns

  * `adjusted_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> adjusted = Image.local_contrast!(image, window_size: 5)
      iex> Image.shape(adjusted) == Image.shape(image)
      true

  """
  @doc since: "0.35.0"
  @doc subject: "Operation"

  @spec local_contrast!(
          image :: Vimage.t(),
          options :: Options.LocalContrast.local_contrast_options()
        ) ::
          Vimage.t() | no_return()

  def local_contrast!(%Vimage{} = image, options \\ []) do
    case local_contrast(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # libvips' `hist_local` takes only 8-bit images and equalizes each band
  # separately, so it is run on the Lab lightness scaled to 0..255 (rounded,
  # since a cast truncates) and the result scaled back and rejoined with the
  # untouched a and b bands. Equalizing R, G and B separately would shift
  # colours towards grey.
  defp local_contrast_lightness(lab, options) do
    window = options.window_size

    with {:ok, lightness} <- Operation.linear(lab[0], [255.0 / 100.0], [0.5]),
         {:ok, lightness} <- Operation.cast(lightness, :VIPS_FORMAT_UCHAR),
         {:ok, lightness} <-
           Operation.hist_local(lightness, window, window, "max-slope": options.max_slope),
         {:ok, lightness} <- Operation.linear(lightness, [100.0 / 255.0], [0.0]),
         {:ok, chroma} <- Operation.extract_band(lab, 1, n: 2),
         {:ok, joined} <- Operation.bandjoin([lightness, chroma]) do
      Operation.copy(joined, interpretation: :VIPS_INTERPRETATION_LAB)
    end
  end

  @doc """
  Apply an adjustment to an image's saturation
  (chroma).

  The image is converted to the [LCh color space](https://en.wikipedia.org/wiki/HCL_color_space),
  multiplies the chroma band by the provided float and converts
  the image back to its original color space.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `saturation` is any number that is `0.0` or greater. A number
    less than `1.0` means reduce saturation and `0.0` gives a grey
    image. A number greater than `1.0` means increase saturation.

  ### Returns

  * `{:ok, adjusted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, saturated} = Image.saturation(image, 1.5)
      iex> Image.shape(saturated) == Image.shape(image)
      true

  """
  @doc since: "0.34.0"
  @doc subject: "Basic Adjustments"

  @spec saturation(image :: Vimage.t(), saturation :: float()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def saturation(%Vimage{} = image, saturation) when is_multiplier(saturation) do
    without_alpha_band(image, fn image ->
      with_saturation(image, saturation, &Image.Math.multiply(&1, [1.0, saturation, 1.0]))
    end)
  end

  def saturation(%Vimage{} = _image, saturation) do
    invalid_argument(
      :saturation,
      "saturation",
      saturation,
      "a number greater than or equal to 0"
    )
  end

  # Applies `fun` to the image in the LCh color space. The way back from LCh
  # rounds each channel by itself, which leaves those of a color with no
  # saturation a little apart, so such an image is made grey first.
  defp with_saturation(image, saturation, fun) when saturation == 0 do
    with_colorspace(image, :lch, fn lch ->
      with {:ok, lch} <- fun.(lch) do
        to_grey(lch, Vimage.interpretation(image))
      end
    end)
  end

  defp with_saturation(image, _saturation, fun) do
    with_colorspace(image, :lch, fun)
  end

  # The grey of the same depth as the color space the image returns to.
  defp to_grey(image, :VIPS_INTERPRETATION_sRGB) do
    Operation.colourspace(image, :VIPS_INTERPRETATION_B_W)
  end

  defp to_grey(image, :VIPS_INTERPRETATION_RGB16) do
    Operation.colourspace(image, :VIPS_INTERPRETATION_GREY16)
  end

  defp to_grey(image, _interpretation) do
    {:ok, image}
  end

  @doc """
  Apply an adjustment to an image's saturation
  (chroma) or raises an exception.

  The image is converted to the [LCh color space](https://en.wikipedia.org/wiki/HCL_color_space),
  multiplies the chroma band by the provided float and converts
  the image back to its original color space.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `saturation` is any number that is `0.0` or greater. A number
    less than `1.0` means reduce saturation and `0.0` gives a grey
    image. A number greater than `1.0` means increase saturation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `adjusted_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> saturated = Image.saturation!(image, 0.5)
      iex> Image.shape(saturated) == Image.shape(image)
      true

  """
  @doc since: "0.34.0"
  @doc subject: "Basic Adjustments"

  @spec saturation!(image :: Vimage.t(), saturation :: float()) :: Vimage.t() | no_return()
  def saturation!(%Vimage{} = image, saturation) do
    case saturation(image, saturation) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Applies a gamma adjustment to an image.

  Each band's value is raised to the power of `1 / exponent`.
  The default `exponent` of `1.0` is a no-op; values greater
  than `1.0` brighten the midtones (a "lift"); values less than
  `1.0` darken them (a "crush").

  Gamma is a simple per-band curve and does not change the
  image's working color space. Alpha bands are preserved.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `exponent` is a positive number. The default is `1.0`.
    Values in `(0.0, 1.0)` darken; values in `(1.0, ∞)`
    brighten. Imgix's `gam=`, Cloudflare's `gamma=`, and
    Cloudinary's `e_gamma:` all use this convention.

  ### Returns

  * `{:ok, adjusted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _brighter} = Image.gamma(image, 1.4)

  """
  @doc since: "0.67.0"
  @doc subject: "Basic Adjustments"

  @spec gamma(image :: Vimage.t(), exponent :: number()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def gamma(image, exponent \\ 1.0)

  def gamma(%Vimage{} = image, exponent) when is_multiplier(exponent) and exponent > 0.0 do
    Operation.gamma(image, exponent: exponent)
  end

  def gamma(%Vimage{} = _image, exponent) do
    invalid_argument(:gamma, "exponent", exponent, "a number greater than 0.0")
  end

  @doc """
  Applies a gamma adjustment to an image or raises on error.

  See `gamma/2` for argument and option documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `exponent` is the gamma exponent as a positive number.
    The default is `1.0`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> _brighter = Image.gamma!(image, 1.4)

  """
  @doc since: "0.67.0"
  @doc subject: "Basic Adjustments"

  @spec gamma!(image :: Vimage.t(), exponent :: number()) :: Vimage.t() | no_return()
  def gamma!(%Vimage{} = image, exponent \\ 1.0) do
    case gamma(image, exponent) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Applies a sepia tone to an image.

  Sepia is a per-pixel colour-matrix transform applied in sRGB.
  An image in any other colour space is converted to sRGB,
  toned and converted back, so a greyscale image stays
  greyscale and keeps only the tone's change in lightness.
  Alpha bands are preserved.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `strength` is a number in `[0.0, 1.0]`. The default is
    `1.0` (full sepia). `0.0` is the identity (no change);
    intermediate values blend the sepia matrix with the
    identity, matching imgix's `sepia=N` 0–100 percentage
    convention divided by 100.

  ### Returns

  * `{:ok, sepia_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _toned} = Image.sepia(image)
      iex> {:ok, _half} = Image.sepia(image, 0.5)

  """
  @doc since: "0.67.0"
  @doc subject: "Basic Adjustments"

  @spec sepia(image :: Vimage.t(), strength :: number()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def sepia(image, strength \\ 1.0)

  def sepia(%Vimage{} = image, strength)
      when is_multiplier(strength) and strength <= 1.0 do
    matrix = blend_with_identity(@sepia_matrix, strength)

    without_alpha_band(image, fn image ->
      with_colorspace(image, :srgb, fn srgb ->
        with {:ok, m} <- VipsImage.new_matrix_from_array(3, 3, matrix) do
          Operation.recomb(srgb, m)
        end
      end)
    end)
  end

  def sepia(%Vimage{} = _image, strength) do
    invalid_argument(:sepia, "strength", strength, "a number in 0.0..1.0")
  end

  @doc """
  Applies a sepia tone to an image or raises on error.

  See `sepia/2` for argument and option documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `strength` is the strength of the sepia tone from `0.0`
    to `1.0`. The default is `1.0`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> toned = Image.sepia!(image)
      iex> Image.shape(toned) == Image.shape(image)
      true

  """
  @doc since: "0.67.0"
  @doc subject: "Basic Adjustments"

  @spec sepia!(image :: Vimage.t(), strength :: number()) :: Vimage.t() | no_return()
  def sepia!(%Vimage{} = image, strength \\ 1.0) do
    case sepia(image, strength) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Applies a single-colour tint to an image.

  The image's luminance is multiplied by the supplied tint
  colour. White source pixels become the tint colour, black
  source pixels remain black, and intermediate luminances scale
  linearly. The tint is applied in sRGB: an image in any other
  colour space is converted to sRGB, tinted and converted back,
  so a greyscale image stays greyscale and keeps only the
  tint's change in lightness. Alpha bands are preserved
  unchanged.

  Useful for the imgix `monochrome=#hex` /
  ImageKit `e-monochrome` family of CDN options, where a
  photograph is rendered as a coloured monochrome.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `color` is any `t:Image.Pixel.t/0`, as `Image.Pixel.to_srgb/1`
    accepts it: a hex string, a CSS named colour atom, an
    `[r, g, b]` list (0–255), or any `Color.*` struct. An alpha in
    the colour is ignored.

  ### Returns

  * `{:ok, tinted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _gold} = Image.tint(image, "#a08020")

  """
  @doc since: "0.67.0"
  @doc subject: "Basic Adjustments"

  @spec tint(image :: Vimage.t(), color :: Image.Pixel.t() | binary() | atom()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def tint(%Vimage{} = image, color) do
    without_alpha_band(image, fn image ->
      with_colorspace(image, :srgb, &tint_srgb(&1, color))
    end)
  end

  @doc """
  Applies a single-colour tint to an image or raises on error.

  See `tint/2` for argument documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `color` is any color accepted by `Image.Pixel.to_pixel/3`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> tinted = Image.tint!(image, "#a08020")
      iex> Image.shape(tinted) == Image.shape(image)
      true

  """
  @doc since: "0.67.0"
  @doc subject: "Basic Adjustments"

  @spec tint!(image :: Vimage.t(), color :: Image.Pixel.t() | binary() | atom()) ::
          Vimage.t() | no_return()
  def tint!(%Vimage{} = image, color) do
    case tint(image, color) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # The colour is three channels in 0..255 (and an alpha, which is
  # ignored) in the ICC profile of the image, or else in sRGB. Each
  # output channel is the source luminance scaled by the corresponding
  # tint channel: out_r = luma * r/255, etc. One libvips `recomb` pass
  # replaces a `to_colorspace(:bw) → bandjoin → linear` chain that would
  # produce a 3-band image with a stale B&W interpretation flag.
  defp tint_srgb(srgb, color) do
    with {:ok, [r, g, b | _]} <- Image.Error.put_operation(tint_color(srgb, color), :tint),
         {:ok, matrix} <- VipsImage.new_matrix_from_array(3, 3, tint_matrix(r, g, b)) do
      Operation.recomb(srgb, matrix)
    end
  end

  defp tint_color(%Vimage{} = srgb, color) do
    if bands(srgb) == 3 do
      Image.Pixel.to_pixel(srgb, color)
    else
      Image.Pixel.to_srgb(color)
    end
  end

  defp tint_matrix(r, g, b) do
    [
      [@luma_r * r / 255, @luma_g * r / 255, @luma_b * r / 255],
      [@luma_r * g / 255, @luma_g * g / 255, @luma_b * g / 255],
      [@luma_r * b / 255, @luma_g * b / 255, @luma_b * b / 255]
    ]
  end

  @doc """
  Applies an alpha-gradient fade-out to one or more edges of
  an image.

  Each requested edge gets a linear alpha ramp from `0` at the
  outer pixel to `255` at `:length` pixels in. The resulting
  per-edge masks are combined with a per-pixel minimum (the
  most-faded value wins at corners), and the combined mask is
  multiplied into the image's alpha band. If the image has no
  alpha band, an opaque one is added first.

  Useful for the Cloudinary `e_fade:N` family of CDN options.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:edges` is an atom or a list of atoms drawn from
    `:top`, `:bottom`, `:left`, `:right`. The atom `:all`
    is shorthand for all four edges. The default is
    `:bottom`.

  * `:length` is the fade distance. Either an integer number
    of pixels, or a float in `(0.0, 1.0]` interpreted as a
    fraction of the relevant dimension (image height for
    `:top` / `:bottom`, width for `:left` / `:right`). The
    default is `0.2` (20% of the dimension).

  ### Returns

  * `{:ok, faded_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
      iex> {:ok, _faded} = Image.fade(image, edges: [:bottom, :right], length: 0.15)

  """
  @doc since: "0.67.0"
  @doc subject: "Operation"

  @spec fade(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def fade(%Vimage{} = image, options \\ []) do
    edges =
      options
      |> Keyword.get(:edges, :bottom)
      |> normalise_fade_edges()

    length_opt = Keyword.get(options, :length, 0.2)

    with :ok <- validate_fade_edges(edges),
         :ok <- validate_fade_length(length_opt),
         {:ok, masks} <- build_fade_masks(image, edges, length_opt) do
      combined = combine_masks_min(masks)
      apply_fade_mask(image, combined)
    end
  end

  @doc """
  Applies an alpha-gradient fade-out to an image, or raises on
  error. See `fade/2` for argument and option documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See `fade/2` for the options.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(50, 50, color: :magenta)
      iex> faded = Image.fade!(image, edges: [:bottom], length: 10)
      iex> Image.has_alpha?(faded)
      true

  """
  @doc since: "0.67.0"
  @doc subject: "Operation"

  @spec fade!(image :: Vimage.t(), options :: Keyword.t()) :: Vimage.t() | no_return()
  def fade!(%Vimage{} = image, options \\ []) do
    case fade(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  defp normalise_fade_edges(:all) do
    @valid_fade_edges
  end

  defp normalise_fade_edges(edge) when is_atom(edge) do
    [edge]
  end

  defp normalise_fade_edges(edges) when is_list(edges) do
    edges
  end

  defp validate_fade_edges(edges) do
    invalid = Enum.reject(edges, &(&1 in @valid_fade_edges))

    if invalid == [] do
      :ok
    else
      {:error,
       %Image.Error{
         reason: :invalid_option,
         operation: :fade,
         value: {:edges, invalid},
         message:
           "Invalid fade edge(s): #{inspect(invalid)}. " <>
             "Allowed: #{inspect(@valid_fade_edges)} or :all"
       }}
    end
  end

  # Build one full-image-sized greyscale mask per edge. Each
  # mask is white (255) where the image is fully visible and
  # ramps to black (0) at the edge over the configured length.
  defp build_fade_masks(image, edges, length_opt) do
    width = width(image)
    height = height(image)

    Enum.reduce_while(edges, {:ok, []}, fn edge, {:ok, acc} ->
      length_px = fade_length(edge, length_opt, width, height)

      case build_fade_edge_mask(width, height, edge, length_px) do
        {:ok, mask} -> {:cont, {:ok, [mask | acc]}}
        other -> {:halt, other}
      end
    end)
  end

  defp validate_fade_length(length) when is_float(length) and length > 0.0 and length <= 1.0 do
    :ok
  end

  defp validate_fade_length(length) when is_integer(length) and length > 0 do
    :ok
  end

  defp validate_fade_length(length) do
    message =
      "Invalid :length option. Must be a positive integer number of pixels or " <>
        "a float fraction greater than 0.0 and less than or equal to 1.0. " <>
        "Found #{inspect(length)}"

    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :fade,
       value: {:length, length},
       message: message
     }}
  end

  defp fade_length(edge, length, _width, height)
       when edge in [:top, :bottom] and is_float(length) do
    round(length * height)
  end

  defp fade_length(edge, length, width, _height)
       when edge in [:left, :right] and is_float(length) do
    round(length * width)
  end

  defp fade_length(_edge, length, _width, _height) when is_integer(length) and length > 0 do
    length
  end

  # A 1-band 8-bit mask that is 255 in the body of the image and
  # falls linearly to 0 at the requested edge over `length_px`,
  # measured at pixel centres. It is computed with arithmetic rather
  # than drawn as SVG so that it works where SVG loading is
  # unavailable or disabled.
  defp build_fade_edge_mask(width, height, edge, length_px) do
    {band, scale, offset} = fade_axis(edge, width, height)
    gain = 255 / max(length_px, 1)

    with {:ok, xyz} <- Operation.xyz(width, height),
         {:ok, coordinate} <- Operation.extract_band(xyz, band),
         {:ok, ramp} <- Operation.linear(coordinate, [scale * gain], [offset * gain + 0.5]) do
      Operation.cast(ramp, :VIPS_FORMAT_UCHAR)
    end
  end

  # The band of the coordinate image that runs across the edge, and
  # the distance from the edge to a pixel centre as
  # `scale * coordinate + offset`.
  defp fade_axis(:top, _width, _height) do
    {1, 1, 0.5}
  end

  defp fade_axis(:bottom, _width, height) do
    {1, -1, height - 0.5}
  end

  defp fade_axis(:left, _width, _height) do
    {0, 1, 0.5}
  end

  defp fade_axis(:right, width, _height) do
    {0, -1, width - 0.5}
  end

  @doc """
  Composites a soft drop shadow underneath the image's
  alpha-shaped silhouette.

  Useful for the ImageKit `e-shadow` and Cloudinary
  `e_shadow` CDN options, and for general UI use.

  The output is the same size as the input. Shadow content
  that would fall outside the input bounds is clipped — pad
  the input with `Image.embed/3` first if you need shadow
  spill-out.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`. If the image has
    no alpha band, an opaque one is added first so the
    shadow takes the rectangular shape of the image.

  * `options` is a keyword list of options.

  ### Options

  * `:color` is the shadow colour. Any value
    `Image.Pixel.to_pixel/3` accepts. Default `:black`.

  * `:opacity` is any `t:Image.Pixel.opacity/0` controlling the
    shadow's overall intensity. Default `0.5`.

  * `:sigma` is the Gaussian blur sigma applied to the
    shadow's alpha to soften its edges. A larger value
    produces a softer, more diffuse shadow. Default `5.0`.

  * `:dx` is the horizontal shadow offset in pixels.
    Positive values shift the shadow to the right. Default
    `0`.

  * `:dy` is the vertical shadow offset in pixels. Positive
    values shift the shadow down. Default
    `round(sigma * 2)`.

  ### Returns

  * `{:ok, image_with_shadow}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _shadowed} = Image.drop_shadow(image, sigma: 8.0, dy: 12)

  """
  @doc since: "0.67.0"
  @doc subject: "Operation"

  @spec drop_shadow(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def drop_shadow(%Vimage{} = image, options \\ []) do
    color = Keyword.get(options, :color, :black)
    dx = Keyword.get(options, :dx, 0)

    with {:ok, {opacity, sigma}} <- validate_drop_shadow_args(options),
         {:ok, image} <- ensure_alpha(image) do
      dy = Keyword.get(options, :dy, round(sigma * 2))
      width = width(image)
      height = height(image)
      {_colour_bands, alpha} = split_alpha(image)

      # The shadow and the transparent canvas it sits on must share the
      # source's interpretation and band format. Built as 8-bit sRGB they
      # composite in 8-bit value space, which scales a 16-bit or float
      # alpha wrongly and reduces a non-8-bit shadow colour to near-black.
      shadow_format = band_format(image)
      shadow_interpretation = colorspace(image)
      transparent = List.duplicate(0, bands(image))

      # Shadow alpha = source alpha × opacity, blurred to
      # soften the silhouette's edges.
      use Image.Math
      shadow_alpha_f = alpha * opacity

      with {:ok, shadow_alpha} <- Operation.cast(shadow_alpha_f, Vix.Vips.Image.format(alpha)),
           {:ok, blurred} <- Operation.gaussblur(shadow_alpha, sigma),
           {:ok, pixel} <-
             Image.Error.put_operation(Image.Pixel.to_pixel(image, color), :drop_shadow),
           {:ok, shadow_color} <-
             Image.new(width, height,
               color: Image.Pixel.strip_alpha(pixel, image),
               format: shadow_format,
               colorspace: shadow_interpretation
             ),
           {:ok, shadow} <- add_alpha(shadow_color, blurred),
           {:ok, base} <-
             Image.new(width, height,
               color: transparent,
               format: shadow_format,
               colorspace: shadow_interpretation
             ),
           {:ok, base_with_shadow} <-
             Operation.composite2(base, shadow, :VIPS_BLEND_MODE_OVER, x: dx, y: dy),
           {:ok, composed} <-
             Operation.composite2(base_with_shadow, image, :VIPS_BLEND_MODE_OVER, x: 0, y: 0) do
        restore_colorspace(composed, shadow_interpretation, shadow_format)
      end
    end
  end

  @doc """
  Composites a soft drop shadow under an image, or raises on
  error. See `drop_shadow/2` for argument and option
  documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options. See
    `drop_shadow/2` for the options.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(30, 30, color: :red)
      iex> shadowed = Image.drop_shadow!(image)
      iex> Image.shape(shadowed)
      {30, 30, 4}

  """
  @doc since: "0.67.0"
  @doc subject: "Operation"

  @spec drop_shadow!(image :: Vimage.t(), options :: Keyword.t()) :: Vimage.t() | no_return()
  def drop_shadow!(%Vimage{} = image, options \\ []) do
    case drop_shadow(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # `Operation.composite2/4` composites in 8-bit sRGB and returns its
  # result there for every interpretation outside the sRGB family, so
  # `:scrgb`, `:lab`, `:lch` and `:cmyk` images come back converted and
  # `:cmyk` loses a band. Put the result back into the interpretation
  # and band format it arrived in, so adding a shadow never silently
  # changes the image's type. `:srgb`, `:rgb16` and `:grey16` survive
  # the composite unchanged and skip the conversion.
  defp restore_colorspace(image, interpretation, format) do
    if colorspace(image) == interpretation and band_format(image) == format do
      {:ok, image}
    else
      to_colorspace(image, interpretation)
    end
  end

  defp validate_drop_shadow_args(options) do
    opacity = Keyword.get(options, :opacity, 0.5)
    sigma = Keyword.get(options, :sigma, 5.0)

    with {:ok, opacity} <- validate_drop_shadow_opacity(opacity),
         :ok <- validate_drop_shadow_sigma(sigma) do
      {:ok, {opacity, sigma}}
    end
  end

  defp validate_drop_shadow_opacity(opacity) do
    case Image.Pixel.opacity_fraction(opacity) do
      {:ok, normalized} ->
        {:ok, normalized}

      {:error, _reason} ->
        {:error,
         %Image.Error{
           reason: :invalid_option,
           operation: :drop_shadow,
           value: {:opacity, opacity},
           message:
             ":opacity must be a float in 0.0..1.0, an integer in 0..255, " <>
               ":transparent or :opaque. Found #{inspect(opacity)}"
         }}
    end
  end

  defp validate_drop_shadow_sigma(sigma) when is_number(sigma) and sigma > 0.0 do
    :ok
  end

  defp validate_drop_shadow_sigma(sigma) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :drop_shadow,
       value: {:sigma, sigma},
       message: ":sigma must be a positive number. Found #{inspect(sigma)}"
     }}
  end

  defp combine_masks_min([single]) do
    single
  end

  defp combine_masks_min([first | rest]) do
    use Image.Math

    Enum.reduce(rest, first, fn mask, acc ->
      # Per-pixel min via the standard libvips idiom: a where
      # a < b, otherwise b.
      if_then_else!(acc < mask, acc, mask)
    end)
  end

  # Multiply the combined fade mask into the image's alpha
  # band. Adds an opaque alpha band first if the image has
  # none.
  defp apply_fade_mask(image, mask_u8) do
    with {:ok, image} <- ensure_alpha(image) do
      scale_alpha_by_mask(image, mask_u8)
    end
  end

  defp scale_alpha_by_mask(image, mask_u8) do
    use Image.Math

    {colour_bands, alpha} = split_alpha(image)
    scaled_alpha = alpha * mask_u8 / 255.0

    # `mask_u8 / 255.0` is a 0.0..1.0 multiplier, so the product stays
    # within the alpha band's range. Cast back to the band's own format
    # rather than to uchar, which would saturate a 16-bit alpha and
    # collapse a float one into a hard step.
    alpha_format = Vix.Vips.Image.format(alpha)

    with {:ok, scaled_alpha} <- Operation.cast(scaled_alpha, alpha_format) do
      add_alpha(colour_bands, scaled_alpha)
    end
  end

  # Blend a 3x3 colour matrix with the 3x3 identity by
  # `strength`. Result is row-major nested lists ready for
  # `Vix.Vips.Image.new_matrix_from_array/3`.
  defp blend_with_identity(matrix, 1.0) do
    matrix
  end

  defp blend_with_identity(matrix, strength) do
    inv = 1.0 - strength

    matrix
    |> Enum.with_index()
    |> Enum.map(fn {row, i} ->
      row
      |> Enum.with_index()
      |> Enum.map(fn {value, j} ->
        identity =
          if i == j do
            1.0
          else
            0.0
          end

        inv * identity + strength * value
      end)
    end)
  end

  @doc """
  Reduces an image's tonal range to `levels` distinct values
  per band ("posterize").

  Each band's range is divided into `levels` equal steps, and every
  value in a step becomes one of `levels` values spread evenly from
  the lowest to the highest the band can hold. With 2 levels an
  8-bit band becomes 0 or 255, and with 4 levels 0, 85, 170 or 255.
  The result is a flat-shaded, comic-strip rendering of the source.

  Alpha bands are preserved unchanged. The image is processed
  in its current colour space — call `to_colorspace/2` first
  to posterize against a different working space.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` whose bands hold
    unsigned integers, such as 8-bit or 16-bit RGB, grey or CMYK,
    or floats from `0.0` to `1.0`, such as scRGB.

  * `levels` is an integer in `2..256`. Lower values produce
    flatter output; `2` is a strict two-tone per band.

  ### Returns

  * `{:ok, posterized_image}`, or

  * `{:error, reason}`. An image in a colour space whose bands
    have other ranges, such as Lab or LCh, returns
    `{:error, %Image.Error{reason: :invalid_argument}}`.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _flat} = Image.posterize(image, 4)

  """
  @doc since: "0.67.0"
  @doc subject: "Operation"

  @spec posterize(image :: Vimage.t(), levels :: pos_integer()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def posterize(%Vimage{} = image, levels)
      when is_integer(levels) and levels >= 2 and levels <= 256 do
    case posterize_range(image) do
      {:ok, range} -> without_alpha_band(image, &quantize(&1, levels, range))
      {:error, _reason} = error -> error
    end
  end

  def posterize(%Vimage{} = _image, levels) do
    invalid_argument(:posterize, "levels", levels, "an integer in 2..256")
  end

  # The highest value a band holds, and the width of the range that the
  # steps divide: one more than the highest for an integer band, so that
  # the highest value falls in the last step.
  defp posterize_range(image) do
    if Map.has_key?(@color_space_band_maxima, colorspace(image)) do
      posterize_unsupported(image)
    else
      format_range(band_format(image), image)
    end
  end

  defp format_range({:u, bits}, _image) do
    highest = :math.pow(2, bits) - 1
    {:ok, {highest, highest + 1, true}}
  end

  defp format_range({:f, _bits}, _image) do
    {:ok, {1.0, 1.0, false}}
  end

  defp format_range(_format, image) do
    posterize_unsupported(image)
  end

  defp posterize_unsupported(image) do
    invalid_argument(
      :posterize,
      "colour space",
      colorspace(image),
      "one whose bands hold unsigned integers or floats from 0.0 to 1.0"
    )
  end

  # Each value becomes the index of its step, clamped for floats beyond
  # 0.0..1.0, and the index is spread back over the range.
  defp quantize(bands, levels, {highest, width, integer?}) do
    format = Vix.Vips.Image.format(bands)

    with {:ok, scaled} <- Operation.linear(bands, [levels / width], [0.0]),
         {:ok, step} <- Operation.round(scaled, :VIPS_OPERATION_ROUND_FLOOR),
         {:ok, step} <- Operation.clamp(step, max: levels - 1.0),
         {:ok, spread} <- Operation.linear(step, [highest / (levels - 1)], [0.0]),
         {:ok, spread} <- round_for(spread, integer?) do
      Operation.cast(spread, format)
    end
  end

  defp round_for(image, true) do
    Operation.round(image, :VIPS_OPERATION_ROUND_RINT)
  end

  defp round_for(image, false) do
    {:ok, image}
  end

  @doc """
  Reduces an image's tonal range to `levels` distinct values
  per band, or raises on error.

  See `posterize/2` for argument documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `levels` is the number of distinct values per band, an
    integer in `2..256`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(5, 5, color: [100, 150, 200])
      iex> posterized = Image.posterize!(image, 4)
      iex> Image.get_pixel!(posterized, 2, 2)
      [85, 170, 255]

  """
  @doc since: "0.67.0"
  @doc subject: "Operation"

  @spec posterize!(image :: Vimage.t(), levels :: pos_integer()) :: Vimage.t() | no_return()
  def posterize!(%Vimage{} = image, levels) do
    case posterize(image, levels) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Turns an image black and white at a level of luminance.

  The image is converted to greyscale, and each pixel becomes
  white (`255`) where its grey value is at least `level` and black
  (`0`) where it is less. The result is a single-band 8-bit `:bw`
  image. An alpha band is kept, as 8 bits.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`, in any color space and
    of any depth.

  * `level` is the grey value, an integer in `0..255`, at and above
    which a pixel is white. The default is `128`.

  ### Returns

  * `{:ok, black_and_white_image}`, or

  * `{:error, reason}`.

  ### Notes

  * The gain map of an UltraHDR image is removed, as by
    `to_colorspace/2`, since the result has no HDR rendition.

  ### Example

      iex> image = Image.new!(2, 1, color: [100, 150, 200])
      iex> {:ok, bitonal} = Image.threshold(image, 128)
      iex> Image.get_pixel!(bitonal, 0, 0)
      [255]

  """
  @doc since: "1.1.0"
  @doc subject: "Operation"

  @spec threshold(image :: Vimage.t(), level :: 0..255) ::
          {:ok, Vimage.t()} | {:error, error()}
  def threshold(image, level \\ 128)

  def threshold(%Vimage{} = image, level) when is_integer(level) and level in 0..255 do
    with {:ok, grey} <- to_colorspace(image, :bw) do
      grey
      |> without_alpha_band(&at_least(&1, level))
      |> Image.Error.put_operation(:threshold)
    end
  end

  def threshold(%Vimage{} = _image, level) do
    invalid_argument(:threshold, "level", level, "an integer in 0..255")
  end

  defp at_least(grey, level) do
    Operation.relational_const(grey, :VIPS_OPERATION_RELATIONAL_MOREEQ, [level * 1.0])
  end

  @doc """
  Turns an image black and white at a level of luminance, or
  raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `level` is the grey value, an integer in `0..255`, at and above
    which a pixel is white, as for `threshold/2`. The default is
    `128`.

  ### Returns

  * `black_and_white_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(2, 1, color: [100, 150, 200])
      iex> bitonal = Image.threshold!(image, 200)
      iex> Image.get_pixel!(bitonal, 0, 0)
      [0]

  """
  @doc since: "1.1.0"
  @doc subject: "Operation"

  @spec threshold!(image :: Vimage.t(), level :: 0..255) :: Vimage.t() | no_return()
  def threshold!(%Vimage{} = image, level \\ 128) do
    case threshold(image, level) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Draws an image as a cartoon: flat regions of color, dark areas
  filled with black, and black outlines.

  The image is smoothed into flat regions while keeping their edges,
  its darkest areas become black, its colors are reduced and made
  brighter, and the outlines of its shapes are drawn in black. It
  is fitted to Cloudinary's `e_cartoonify`, so the same line strength
  and color reduction give a similar picture.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:line_strength` is the strength of the black outlines, a number
    from `0` (none, only the darkest areas are black) to `100`. The
    default is `50`.

  * `:color_reduction` is how far the colors are reduced, a number
    from `0` to `100`, where more reduction gives fewer, lighter and
    more saturated colors. `:bw` gives a light grey image with the
    same outlines instead. The default is `50`.

  ### Returns

  * `{:ok, cartoon}`, an 8-bit sRGB image, or a one-band `:bw` image
    for `color_reduction: :bw`. An alpha band is kept. Or

  * `{:error, reason}`.

  ### Notes

  * The sizes of the smoothing and the outlines are in pixels, so
    the outlines are relatively finer on a larger image.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _cartoon} = Image.cartoonify(image, line_strength: 30, color_reduction: :bw)

  """
  @doc since: "1.1.0"
  @doc subject: "Operation"

  @spec cartoonify(image :: Vimage.t(), options :: Keyword.t()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def cartoonify(%Vimage{} = image, options \\ []) do
    with {:ok, line_strength} <- cartoon_option(options, :line_strength),
         {:ok, color_reduction} <- cartoon_option(options, :color_reduction),
         {:ok, srgb} <- to_colorspace(image, :srgb) do
      without_alpha_band(srgb, &cartoon(&1, line_strength / 100, color_reduction))
    end
  end

  defp cartoon_option(options, name) do
    case Keyword.get(options, name, 50) do
      value when is_number(value) and value >= 0 and value <= 100 ->
        {:ok, value}

      :bw when name == :color_reduction ->
        {:ok, :bw}

      value ->
        invalid_cartoon_option(name, value)
    end
  end

  defp invalid_cartoon_option(name, value) do
    expected =
      if name == :color_reduction do
        "a number from 0 to 100, or :bw"
      else
        "a number from 0 to 100"
      end

    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :cartoonify,
       value: {name, value},
       message: "Invalid #{inspect(name)} #{inspect(value)}. Must be #{expected}"
     }}
  end

  defp cartoon(image, line_strength, color_reduction) do
    with {:ok, smooth} <- cartoon_smooth(image),
         {:ok, grey} <- to_colorspace(smooth, :bw),
         {:ok, base} <- cartoon_base(smooth, grey, line_strength, color_reduction),
         {:ok, lines} <- cartoon_lines(grey, line_strength, color_reduction),
         {:ok, lines} <- round_lines(lines, cartoon_step(:rounding, line_strength)),
         {:ok, softened} <- soften(lines, cartoon_step(:softness, line_strength)),
         {:ok, keep} <- Operation.linear(softened, [-1 / 255], [1.0]),
         {:ok, drawn} <- Operation.multiply(base, keep) do
      Operation.cast(drawn, :VIPS_FORMAT_UCHAR)
    end
  end

  # Two passes of a median filter flatten the image into regions with
  # sharp edges. The window is made smaller to fit a very small image, and
  # an image under 3 pixels high or wide is not smoothed.
  defp cartoon_smooth(image) do
    size = Enum.min([@cartoon.median_size, width(image), height(image)])
    median_twice(image, size - rem(size + 1, 2))
  end

  defp median_twice(image, size) when size < 3 do
    {:ok, image}
  end

  defp median_twice(image, size) do
    middle = div(size * size, 2)

    with {:ok, once} <- Operation.rank(image, size, size, middle) do
      Operation.rank(once, size, size, middle)
    end
  end

  # For :bw, the grey in a few flat levels, made lighter and more
  # contrasting. Otherwise the colors made more saturated, posterized and
  # brightened as the reduction rises, and darkened a little as the line
  # strength rises.
  defp cartoon_base(_smooth, grey, _line_strength, :bw) do
    gain = @cartoon.bw_gain

    with {:ok, flat} <- posterize(grey, @cartoon.bw_levels),
         {:ok, light} <- Operation.linear(flat, [gain], [255 - gain * @cartoon.bw_white]) do
      Operation.cast(light, :VIPS_FORMAT_UCHAR)
    end
  end

  defp cartoon_base(smooth, _grey, line_strength, color_reduction) do
    reduction = color_reduction / 100
    levels = round(cartoon_step(:levels, reduction))
    gain = cartoon_step(:gain, reduction)
    lift = cartoon_step(:lift, line_strength)

    with {:ok, saturated} <- saturation(smooth, cartoon_step(:saturation, reduction)),
         {:ok, posterized} <- posterize(saturated, levels),
         {:ok, bright} <- Operation.linear(posterized, [gain], [lift]) do
      Operation.cast(bright, :VIPS_FORMAT_UCHAR)
    end
  end

  # A mask, 255 where the image is drawn black: the areas darker than a
  # level, and the outlines, where the grey is darker than its
  # neighbourhood by less as the line strength rises.
  defp cartoon_lines(grey, line_strength, color_reduction) do
    level =
      if color_reduction == :bw do
        cartoon_step(:bw_dark_level, line_strength)
      else
        cartoon_step(:dark_level, line_strength)
      end

    with {:ok, dark} <-
           Operation.relational_const(grey, :VIPS_OPERATION_RELATIONAL_LESS, [level]) do
      cartoon_outlines(grey, dark, line_strength)
    end
  end

  defp cartoon_outlines(_grey, dark, line_strength) when line_strength == 0 do
    {:ok, dark}
  end

  defp cartoon_outlines(grey, dark, line_strength) do
    contrast = cartoon_step(:edge_contrast, line_strength)

    with {:ok, neighbourhood} <- Operation.gaussblur(grey, @cartoon.edge_sigma),
         {:ok, darker} <- Operation.subtract(neighbourhood, grey),
         {:ok, edges} <-
           Operation.relational_const(darker, :VIPS_OPERATION_RELATIONAL_MORE, [contrast]) do
      Operation.boolean(edges, dark, :VIPS_OPERATION_BOOLEAN_OR)
    end
  end

  # Blurring the mask and cutting it again rounds the lines into blobs.
  defp round_lines(lines, sigma) when sigma < @minimum_cartoon_sigma do
    {:ok, lines}
  end

  defp round_lines(lines, sigma) do
    with {:ok, blurred} <- Operation.gaussblur(lines, sigma) do
      Operation.relational_const(blurred, :VIPS_OPERATION_RELATIONAL_MORE, [100.0])
    end
  end

  defp soften(lines, sigma) when sigma < @minimum_cartoon_sigma do
    {:ok, lines}
  end

  defp soften(lines, sigma) do
    Operation.gaussblur(lines, sigma)
  end

  defp cartoon_step(setting, fraction) do
    {from, to} = Map.fetch!(@cartoon, setting)
    from + (to - from) * fraction
  end

  @doc """
  Draws an image as a cartoon, or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:line_strength` is the strength of the black outlines, from `0`
    to `100`, as for `cartoonify/2`. The default is `50`.

  * `:color_reduction` is how far the colors are reduced, from `0`
    to `100`, or `:bw`, as for `cartoonify/2`. The default is `50`.

  ### Returns

  * `cartoon`, or

  * raises an exception.

  ### Example

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> cartoon = Image.cartoonify!(image, color_reduction: :bw)
      iex> Image.bands(cartoon)
      2

  """
  @doc since: "1.1.0"
  @doc subject: "Operation"

  @spec cartoonify!(image :: Vimage.t(), options :: Keyword.t()) :: Vimage.t() | no_return()
  def cartoonify!(%Vimage{} = image, options \\ []) do
    case cartoonify(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Multiplies an image's alpha band by `factor`.

  If the image has no alpha band, an opaque one is added first
  so that `factor < 1.0` produces a translucent result. The
  colour bands are not changed; this is intentional — the
  operation is an *alpha* adjustment, distinct from a brightness
  or saturation curve.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `factor` is a number in `[0.0, 1.0]`. `1.0` is a no-op (the
    image is returned unchanged when it already has alpha);
    `0.0` makes the entire image fully transparent;
    intermediate values produce proportional translucency.
    Cloudinary's `o_<n>` and ImageKit's `e-opacity` both use
    this `0..1` (or `0..100` percentage) convention.

    Note that `factor` is a multiplier, not a
    `t:Image.Pixel.opacity/0`. It scales whatever alpha each pixel
    already has, so the integer `1` means unchanged here rather
    than the `1/255` it means wherever an opacity is set. Use
    `Image.add_alpha/2` or `Image.Pixel.put_alpha/3` to set an
    opacity rather than scale one.

  ### Returns

  * `{:ok, alpha_adjusted_image}`, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:ok, _half} = Image.multiply_alpha(image, 0.5)

      iex> image = Image.open!("./test/support/images/cat.png")
      iex> {:error, %Image.Error{reason: :invalid_argument}} = Image.multiply_alpha(image, 1.5)

  """
  @doc since: "0.73.0"
  @doc subject: "Operation"

  @spec multiply_alpha(image :: Vimage.t(), factor :: number()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def multiply_alpha(%Vimage{} = image, factor)
      when is_multiplier(factor) and factor <= 1.0 do
    # `Operation.linear/3` promotes the band to float. Cast back to the
    # alpha band's own format so the result keeps the range the image's
    # interpretation defines: 0..255, 0..65_535 or 0.0..1.0. Casting to
    # uchar unconditionally saturates a 16-bit alpha and truncates a
    # float one to zero.
    with {:ok, image} <- ensure_alpha(image),
         {colour_bands, alpha} = split_alpha(image),
         alpha_format = Vix.Vips.Image.format(alpha),
         {:ok, scaled_alpha} <- Operation.linear(alpha, [factor], [0.0]),
         {:ok, scaled_alpha} <- Operation.cast(scaled_alpha, alpha_format) do
      add_alpha(colour_bands, scaled_alpha)
    end
  end

  def multiply_alpha(%Vimage{} = _image, factor) do
    invalid_argument(:multiply_alpha, "factor", factor, "a number in 0.0..1.0")
  end

  @doc """
  Multiplies an image's alpha band by `factor`, or raises on
  error.

  See `multiply_alpha/2` for argument documentation.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `factor` is a number in `[0.0, 1.0]` that the alpha band
    is multiplied by.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(5, 5, color: [10, 20, 30])
      iex> translucent = Image.multiply_alpha!(image, 0.5)
      iex> Image.get_pixel!(translucent, 2, 2)
      [10, 20, 30, 127]

  """
  @doc since: "0.73.0"
  @doc subject: "Operation"

  @spec multiply_alpha!(image :: Vimage.t(), factor :: number()) :: Vimage.t() | no_return()
  def multiply_alpha!(%Vimage{} = image, factor) do
    case multiply_alpha(image, factor) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Apply an curve adjustment to an image's saturation
  (chroma) such that less saturated colors are more
  affected than more saturated colors.

  This operation is similar to the vibrance function
  in Adobe Lightroom. However this implementation does
  not account for skin tones.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `vibrance` is any float greater than `0.0`. A number less
    than `1.0` means reduce vibrance. A number greater than `1.0`
    means increase vibrance.

  * `options` is a keyword list of options.

  ### Options

  * `:threshold` is the saturation level above which no
    adjustment is made. The range is `1..100` with a default
    of `60`.

  ### Returns

  * `{:ok, adjusted_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, adjusted} = Image.vibrance(image, 1.2)
      iex> Image.shape(adjusted) == Image.shape(image)
      true

  """

  # See https://github.com/libvips/libvips/discussions/4039

  @doc since: "0.54.0"
  @doc subject: "Operation"

  @spec vibrance(
          image :: Vimage.t(),
          vibrance :: float(),
          options :: Options.Vibrance.vibrance_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def vibrance(image, vibrance, options \\ [])

  def vibrance(%Vimage{} = image, vibrance, options) when is_multiplier(vibrance) do
    use Image.Math

    with {:ok, options} <- Options.Vibrance.validate_options(options) do
      threshold = options.threshold * 1.0
      curve = logistic_curve_rhs(vibrance)

      with_colorspace(image, :lch, &apply_vibrance_curve(&1, curve, threshold))
    end
  end

  def vibrance(%Vimage{} = _image, vibrance, _options) do
    invalid_argument(
      :vibrance,
      "vibrance",
      vibrance,
      "a number greater than or equal to 0"
    )
  end

  defp apply_vibrance_curve(image, curve, threshold) do
    use Image.Math

    g5 = 255 * image[1] / threshold

    with {:ok, mapped} <- Operation.maplut(g5, curve) do
      Image.join_bands([image[0], threshold * mapped, image[2]])
    end
  end

  @doc """
  Apply an curve adjustment to an image's saturation
  (chroma) such that less saturated colors are more
  affected than more saturated colors. Raises on
  error.

  This operation is similar to the vibrance function
  in Adobe Lightroom. However this implementation does
  not account for skin tones.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `vibrance` is any float greater than `0.0`. A number less
    than `1.0` means reduce vibrance. A number greater than `1.0`
    means increase vibrance.

  * `options` is a keyword list of options.

  ### Options

  * `:threshold` is the saturation level above which no
    adjustment is made. The range is `1..100` with a default
    of `60`.

  ### Returns

  * `adjusted_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> adjusted = Image.vibrance!(image, 1.2)
      iex> Image.shape(adjusted) == Image.shape(image)
      true

  """

  # See https://github.com/libvips/libvips/discussions/4039

  @doc since: "0.54.0"
  @doc subject: "Operation"

  @spec vibrance!(
          image :: Vimage.t(),
          vibrance :: float(),
          options :: Options.Vibrance.vibrance_options()
        ) ::
          Vimage.t() | no_return()

  def vibrance!(%Vimage{} = image, vibrance, options \\ []) do
    case vibrance(image, vibrance, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns a single band image representing the
  right hand side (positive range) of the
  [logistic function](https://en.wikipedia.org/wiki/Logistic_function).

  ### Arguments

  * `k` is a float in the range `-1.0` to `1.0` representing
    the logistic growth rate (slope of the curve).

  ### Returns

  * A single band `t:Vix.Vips.Image.t/0` representing the right hand side
    (positive numbers) of the logistic curve.

  ### Notes

  * This is not a general purpose curve generator. It is used by
    `Image.vibrance/3` and may, in the future, be developed into a more
    general purpose logistic curve function.

  ### Example

      iex> curve = Image.logistic_curve_rhs(0.5)
      iex> Image.shape(curve)
      {256, 1, 1}

  """
  # See https://github.com/libvips/libvips/discussions/4039
  @doc since: "0.54.0"
  @doc subject: "Histogram"

  @spec logistic_curve_rhs(k :: float()) :: Vimage.t()
  def logistic_curve_rhs(k) when is_multiplier(k) do
    use Image.Math
    k = k - 1.0
    h1 = Operation.identity!() * 1.0
    h2 = 255
    h3 = 6.0 * h1 / h2
    h4 = 2.0 / (1.0 + exp!(-h3)) - 1.0

    h5 = h3 / 6.0
    h6 = h4 - h5
    h7 = k
    h8 = h5 + h7 * h6
    h8
  end

  @doc """
  Reduces noise in an image by applying a median
  filter.

  The implementation uses a [median rank filter](https://en.wikipedia.org/wiki/Median_filter)
  based on ordering the pixel values under a convolution kernel of a given
  window size and extracting the median value.

  The result is appropriate for removing
  [salt and pepper noise](https://en.wikipedia.org/wiki/Salt-and-pepper_noise) and
  may be useful for smoothing gaussian noise in some cases.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `window_size` is the integer size of the convolution kernel used
    in the median rank filter. The default is `3`.

  ### Returns

  * `{:ok, reduced_noise_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, smoothed} = Image.reduce_noise(image)
      iex> Image.shape(smoothed)
      {10, 10, 3}

  """
  @doc since: "0.35.0"
  @doc subject: "Operation"

  @spec reduce_noise(image :: Vimage.t(), window_size :: pos_integer()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def reduce_noise(image, window_size \\ @default_median_window_size)

  def reduce_noise(%Vimage{} = image, window_size)
      when is_integer(window_size) and window_size > 0 do
    rank(image, window_size, &div(&1 * &1, 2))
  end

  def reduce_noise(%Vimage{} = _image, window_size) do
    invalid_argument(:reduce_noise, "window size", window_size, "a positive integer")
  end

  # Gives each pixel the value at `index`, in order of size, of the square of
  # `size` pixels around it. The index is a function of the size, which is
  # smaller for the gain map, though never so small that it has no effect.
  defp rank(image, size, index) do
    image
    |> Operation.rank(size, size, index.(size))
    |> filtered(image, fn gain_map, scale ->
      size = gain_map_window(gain_map, size, scale)
      Operation.rank(gain_map, size, size, index.(size))
    end)
  end

  # libvips ranks an odd window that fits in the image.
  defp gain_map_window(_gain_map, 1, _scale) do
    1
  end

  defp gain_map_window(gain_map, size, scale) do
    size = max(ceil(size * scale), 3)
    odd = size + 1 - rem(size, 2)
    min(odd, min(width(gain_map), height(gain_map)))
  end

  @doc """
  Reduces noise in an image by applying a median
  filter or raises an exception.

  The implementation uses a [median rank filter](https://en.wikipedia.org/wiki/Median_filter)
  based on ordering the pixel values under a convolution kernel of a given
  window size and extracting the median value.

  The result is appropriate for removing
  [salt and pepper noise](https://en.wikipedia.org/wiki/Salt-and-pepper_noise) and
  may be useful for smoothing gaussian noise in some cases.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `window_size` is the integer size of the convolution kernel used
    in the median rank filter. The default is `3`.

  ### Returns

  * `reduced_noise_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> smoothed = Image.reduce_noise!(image, 5)
      iex> Image.shape(smoothed)
      {10, 10, 3}

  """
  @doc since: "0.35.0"
  @doc subject: "Operation"

  @spec reduce_noise!(image :: Vimage.t(), window_size :: pos_integer()) ::
          Vimage.t() | no_return()

  def reduce_noise!(%Vimage{} = image, window_size \\ @default_median_window_size) do
    case reduce_noise(image, window_size) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns an image as a nested list of pixels.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, list}` where `list` is a list of rows where is row is a list
    of pixels and each pixel is a list of numbers. Each pixel will have
    1 to 4 numbers depending on the number of bands in the image.

  * `{:error, reason}`.

  ### Notes

  This function is intended primary for debugging purposes.

  It renders the image to memory as a binary (therefore executing a full
  image pipeline) and then decomposes the binary into a list of lists.

  As a result it can consume considerable amounts of memory and time
  for anything other than small images.

  ### Example

      iex> image = Image.new!(3, 4, color: :green)
      iex> Image.to_list(image)
      {:ok,
       [
         [[0, 128, 0], [0, 128, 0], [0, 128, 0]],
         [[0, 128, 0], [0, 128, 0], [0, 128, 0]],
         [[0, 128, 0], [0, 128, 0], [0, 128, 0]],
         [[0, 128, 0], [0, 128, 0], [0, 128, 0]]
       ]}

  """
  @doc subject: "Matrix", since: "0.62.0"

  @spec to_list(image :: Vimage.t()) ::
          {:ok, list()} | {:error, error()}

  def to_list(%Vimage{} = image) do
    with {:ok, tensor} <- VipsImage.write_to_tensor(image),
         %{data: binary, type: type, shape: {_height, width, bands}} = tensor,
         {:ok, pixels} <- Image.Pixels.pixels_from_binary(binary, type, bands) do
      rows = Enum.chunk_every(pixels, width)
      {:ok, rows}
    end
  end

  @doc """
  Applies an affine transformation to an image.

  This is the shared primitive of the affine family: `Image.translate/4`
  and `Image.shear/4` are thin wrappers that call it with a fixed matrix.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `matrix` is a four-element list of numbers `[a, b, c, d]`
    describing the linear part of the transformation: scale,
    rotation, shear (and reflection via negative scale). An
    input pixel at `(x, y)` is mapped to `(a*x + b*y, c*x + d*y)`.

    Translation is not part of the matrix - use the
    `:idx`/`:idy`/`:odx`/`:ody` displacement options.

    Examples:

    * Identity: `[1, 0, 0, 1]` (the identity matrix with `:idx`
      and `:idy` is `Image.translate/4`).

    * Scale:
      `(sx, sy)`: `[sx, 0, 0, sy]`.

    * Rotate by theta:
      `[:math.cos(t), -:math.sin(t), :math.sin(t), :math.cos(t)]`.

    * Shear:
      `[1, sx, sy, 1]` (this is exactly what `Image.shear/3` builds).

    * Horizontal flip:
      `[-1, 0, 0, 1]`.

  * `options` is a keyword list of options.

  ### Options

  * `:idx` and `:idy` are the horizontal and vertical *input*-space
    displacements (default `0.0`). Applied before the matrix, so the
    shift is itself transformed by it.

  * `:odx` and `:ody` are the horizontal and vertical *output*-space
    displacements (default `0.0`). Applied after the matrix.

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear` (the default), `:bicubic`,
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Affine.interpolate/0` for more information
    about the available options.

  * `:background` defines the color of any generated background
    pixels. This can be specified as a single integer which will
    be applied to all bands, or a list of integers representing the
    color for each band. The color can also be supplied as a CSS
    color name as a string or atom (for example `:misty_rose`), a hex
    string, or `:average`. Wrap it as `{color, opacity: o}` for a
    transparent or semi-transparent fill. See
    `Image.Pixel.to_pixel/2` for the full range of accepted color
    forms.

    If omitted, `libvips`' native all-zeros fill is used:
    transparent for images with an alpha band, black otherwise.

  * `:extend_mode` controls how the interpolator synthesizes the
    one-pixel fringe just beyond the content edge when resampling
    boundary pixels. It does *not* fill the canvas left uncovered by
    the transformation: that area is always filled with
    `:background`. The values are:

    * `:background` (the default) blends the fringe toward the
      `:background` color. This is correct whenever the transform
      exposes canvas (for example a rotation or a scale-down).

    * `:copy` clamps the fringe to the nearest content pixel. Use it
      when the content fills the whole canvas (a pure scale up, a
      sub-pixel translation, an `:output_area` inside the content),
      where the default can leave a faint border along the outermost
      pixels. For a pure scale, `Image.resize/3` avoids this
      entirely.

  * `:output_area` is a four-element list of integers `[left, top,
    width, height]` selecting the rectangle of output space to
    render, overriding the default bounding-box sizing. The result
    is `width` * `height` pixels where local pixel `(x, y)` maps to
    output coordinate `(left + x, top + y)`. Any part of the window
    not covered by the transformed image is filled with `:background`.

    For example, `output_area: [0, 0, Image.width(image),
    Image.height(image)]` keeps the output the same size as the
    input, anchored at the origin.

  ## Transparent backgrounds

  A partially transparent `:background` is reproduced exactly. The one
  exception is a *fully* transparent fill (`opacity: 0`) with non-zero
  color bands: color cannot be recovered from under zero alpha, so it
  is rendered as transparent black rather than the declared color.

  ### Notes

  The output canvas is sized to the bounding box of the
  transformed image and is *not* affected by the displacement
  options. Content displaced beyond the canvas is clipped.

  The gain map of an UltraHDR image is transformed with the image, and
  any area the transform exposes gets the gain that adds no HDR boost.
  See the [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, transformed_image}`, or

  * `{:error, reason}`.

  ### Examples

  Rotate 30 degrees and scale 1.5x in a single resample:

      iex> image = Image.open!("./test/support/images/jose.png")
      iex> angle = :math.pi() / 6
      iex> matrix = [1.5 * :math.cos(angle), -1.5 * :math.sin(angle), 1.5 * :math.sin(angle), 1.5 * :math.cos(angle)]
      iex> {:ok, _rotated_and_scaled} = Image.affine(image, matrix)

  Flip horizontally with a negative `x` scale:

      iex> image = Image.open!("./test/support/images/jose.png")
      iex> {:ok, _flipped} = Image.affine(image, [-1, 0, 0, 1])

  Stretch horizontally only (anisotropic scale):

      iex> image = Image.open!("./test/support/images/jose.png")
      iex> {:ok, _stretched} = Image.affine(image, [2, 0, 0, 1])

  A partially transparent `:background` fills the exposed canvas exactly:

      iex> image = Image.new!(20, 20, color: [255, 0, 0, 255])
      iex> angle = :math.pi() / 4
      iex> matrix = [:math.cos(angle), -:math.sin(angle), :math.sin(angle), :math.cos(angle)]
      iex> {:ok, transformed} = Image.affine(image, matrix, background: [10, 20, 30, 40])
      iex> Image.get_pixel!(transformed, 1, 1)
      [10, 20, 30, 40]

  """
  @doc subject: "Distortion"

  @spec affine(
          image :: Vimage.t(),
          matrix :: [number()],
          options :: Options.Affine.affine_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def affine(image, matrix, options \\ [])

  def affine(%Vimage{} = image, [a, b, c, d], options)
      when is_number(a) and is_number(b) and is_number(c) and is_number(d) do
    with {:ok, options} <- Options.Affine.validate_options(image, options) do
      affine_transform(image, [a, b, c, d], options)
    end
  end

  def affine(%Vimage{}, matrix, _options) do
    {:error,
     %Image.Error{
       reason: :invalid_argument,
       operation: :affine,
       value: matrix,
       message: "Invalid affine matrix. Expected a four-element list of numbers [a, b, c, d]."
     }}
  end

  defp affine_transform(%Vimage{} = image, matrix, options) do
    image
    |> affine_bands(matrix, options)
    |> carry_affine_gain_map(image, matrix, options)
    |> without_cut_off(options)
  end

  # An output area or a displacement can move a part of the image out of the
  # frame, and the previews would still show it.
  defp without_cut_off(result, options) do
    if Enum.any?([:oarea, :idx, :idy, :odx, :ody], &Keyword.has_key?(options, &1)) do
      EmbeddedPreview.drop(result)
    else
      result
    end
  end

  # Applies the same affine transform to the gain map, placed by where libvips
  # put the transformed image, so the gain map stays aligned with it.
  defp carry_affine_gain_map({:ok, output} = result, image, matrix, options) do
    GainMap.carry(result, image, fn gain_map, scale ->
      GainMap.affine(gain_map, scale, image, output, matrix, options)
    end)
  end

  defp carry_affine_gain_map(result, _image, _matrix, _options) do
    result
  end

  defp affine_bands(image, matrix, options) do
    # libvips normally handles alpha premultiplication for affine. With an
    # explicit non-opaque background, however, it injects the background
    # without premultiplying its color bands, so handle that path explicitly.
    if premultiply_explicitly?(image, options) do
      premultiplied_transform(image, options, &Operation.affine(&1, matrix, &2))
    else
      Operation.affine(image, matrix, options)
    end
  end

  # `libvips` resamples alpha images in premultiplied-alpha space and
  # injects the `:background` fill raw into that space, so the fill's
  # color bands come back scaled by `max_alpha / alpha`. Premultiplying
  # the image and the background ourselves (with `premultiplied: true`)
  # makes the fill round-trip exactly. `transform` is a fun receiving
  # the (possibly premultiplied) image and options, returning
  # `{:ok, image}` or `{:error, reason}`.
  defp premultiplied_transform(%Vimage{} = image, options, transform) do
    if has_alpha?(image) do
      band_format = Vix.Vips.Image.format(image)

      with {:ok, opaque_alpha} <- Pixel.alpha_for(image, :opaque),
           options = premultiplied_options(options, opaque_alpha),
           {:ok, premultiplied} <- Operation.premultiply(image),
           {:ok, transformed} <- transform.(premultiplied, options),
           {:ok, unpremultiplied} <- Operation.unpremultiply(transformed) do
        Operation.cast(unpremultiplied, band_format)
      end
    else
      transform.(image, options)
    end
  end

  defp premultiplied_options(options, opaque_alpha) do
    options
    |> Keyword.replace_lazy(:background, &premultiply_pixel(&1, opaque_alpha))
    |> Keyword.put(:premultiplied, true)
  end

  # The `mapim` transforms (perspective warps, distortion, ripple, polar
  # coordinates and `map/3`) cannot yet transform a gain map, so they remove
  # it rather than leave it stale.
  defp mapim(%Vimage{} = image, coordinate_map, options) do
    image
    |> mapim_bands(coordinate_map, options)
    |> GainMap.drop()
  end

  defp mapim_bands(image, coordinate_map, options) do
    # libvips normally handles alpha premultiplication for mapim. With an
    # explicit non-opaque background, however, it injects the background
    # without premultiplying its color bands, so handle that path explicitly.
    if premultiply_explicitly?(image, options) do
      premultiplied_transform(image, options, &Operation.mapim(&1, coordinate_map, &2))
    else
      Operation.mapim(image, coordinate_map, options)
    end
  end

  defp premultiply_explicitly?(image, options) do
    case Keyword.fetch(options, :background) do
      {:ok, background} -> has_alpha?(image) and not opaque?(background, image)
      :error -> false
    end
  end

  # `Image.Pixel` knows the opaque alpha only for the interpretations it can
  # encode. For any other the background is treated as opaque, which leaves
  # the premultiplication to libvips.
  defp opaque?(pixel, image) do
    case Pixel.alpha_for(image, :opaque) do
      {:ok, opaque_alpha} -> List.last(pixel) == opaque_alpha
      {:error, _reason} -> true
    end
  end

  # The background premultiplication must use the same alpha scale as the
  # premultiplied image.
  defp premultiply_pixel(pixel, opaque_alpha) do
    {color_bands, [alpha]} = Enum.split(pixel, -1)
    Enum.map(color_bands, &(&1 * alpha / opaque_alpha)) ++ [alpha]
  end

  @doc """
  Applies an affine transformation to an image or raises
  an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `matrix` is a four-element list of numbers `[a, b, c, d]`.
    See `Image.affine/3`.

  * `options` is a keyword list of options. See `Image.affine/3`.

  ### Returns

  * `transformed_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 10, color: :white)
      iex> transformed = Image.affine!(image, [1, 0, 0, 1])
      iex> Image.shape(transformed)
      {20, 10, 3}

  """
  @doc subject: "Distortion"

  @spec affine!(
          image :: Vimage.t(),
          matrix :: [number()],
          options :: Options.Affine.affine_options()
        ) ::
          Vimage.t() | no_return()

  def affine!(%Vimage{} = image, matrix, options \\ []) do
    case affine(image, matrix, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Translates (shifts) an image within a same-size canvas.

  Translation is an affine transformation with an identity
  matrix and an input displacement of `(dx, dy)`. The canvas
  is not resized, so content shifted beyond an edge is clipped.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `dx` is the number of pixels to shift the image content to
    the right. Negative values shift to the left.

  * `dy` is the number of pixels to shift the image content
    down. Negative values shift up.

  * `options` is a keyword list of options.

  ### Options

  * Any option accepted by `Image.affine/3` (such as `:interpolate`,
    `:background` or `:extend_mode`) is supported.

  Because the canvas is not resized, `:background` fills the area
  vacated by the shift. `:extend_mode` only affects the antialiased
  edge fringe on fractional (sub-pixel) shifts.

  ### Notes

  * The gain map of an UltraHDR image is transformed with the image,
    and any area the transform exposes gets the gain that adds no HDR
    boost. See the [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, translated_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, translated} = Image.translate(image, 3, 2, background: :black)
      iex> Image.shape(translated)
      {10, 10, 3}
      iex> Image.get_pixel!(translated, 0, 0)
      [0, 0, 0]
      iex> Image.get_pixel!(translated, 5, 5)
      [255, 0, 0]

  """
  @doc subject: "Distortion"

  @spec translate(
          image :: Vimage.t(),
          dx :: number(),
          dy :: number(),
          options :: Options.Affine.affine_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def translate(image, dx, dy, options \\ [])

  def translate(%Vimage{} = image, dx, dy, options)
      when is_number(dx) and is_number(dy) do
    image
    |> affine([1, 0, 0, 1], Keyword.merge(options, idx: dx, idy: dy))
    |> Image.Error.put_operation(:translate)
  end

  def translate(%Vimage{} = _image, dx, dy, _options) do
    invalid_argument(
      :translate,
      "displacement",
      {dx, dy},
      "a pair of numbers"
    )
  end

  @doc """
  Translates (shifts) an image within a same-size canvas or
  raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `dx` is the number of pixels to shift the image content to
    the right. Negative values shift to the left.

  * `dy` is the number of pixels to shift the image content
    down. Negative values shift up.

  * `options` is a keyword list of options. See
    `Image.translate/4`.

  ### Returns

  * `translated_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> translated = Image.translate!(image, 3, 2, background: :black)
      iex> Image.get_pixel!(translated, 0, 0)
      [0, 0, 0]

  """
  @doc subject: "Distortion"

  @spec translate!(
          image :: Vimage.t(),
          dx :: number(),
          dy :: number(),
          options :: Options.Affine.affine_options()
        ) ::
          Vimage.t() | no_return()

  def translate!(%Vimage{} = image, dx, dy, options \\ []) do
    case translate(image, dx, dy, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Shears an image.

  Shearing is an affine transformation with the matrix
  `[1, sx, sy, 1]`. `sx` is the horizontal shear proportional
  to `y` and `sy` is the vertical shear proportional to `x`.
  The canvas is sized to the bounding box of the sheared image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `sx` is the horizontal shear factor applied in proportion
    to the `y` coordinate.

  * `sy` is the vertical shear factor applied in proportion to
    the `x` coordinate.

  * `options` is a keyword list of options.

  ### Options

  * Any option accepted by `Image.affine/3` (such as
    `:interpolate`, `:background` or `:extend_mode`) is supported.

  ### Notes

  * The gain map of an UltraHDR image is transformed with the image,
    and any area the transform exposes gets the gain that adds no HDR
    boost. See the [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, sheared_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, sheared} = Image.shear(image, 0.5, 0.0)
      iex> Image.shape(sheared)
      {15, 10, 3}

  """
  @doc subject: "Distortion"

  @spec shear(
          image :: Vimage.t(),
          sx :: number(),
          sy :: number(),
          options :: Options.Affine.affine_options()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def shear(image, sx, sy, options \\ [])

  def shear(%Vimage{} = image, sx, sy, options)
      when is_number(sx) and is_number(sy) do
    image
    |> affine([1, sx, sy, 1], options)
    |> Image.Error.put_operation(:shear)
  end

  def shear(%Vimage{} = _image, sx, sy, _options) do
    invalid_argument(:shear, "shear factors", {sx, sy}, "a pair of numbers")
  end

  @doc """
  Shears an image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `sx` is the horizontal shear factor applied in proportion
    to the `y` coordinate.

  * `sy` is the vertical shear factor applied in proportion to
    the `x` coordinate.

  * `options` is a keyword list of options. See `Image.shear/4`.

  ### Returns

  * `sheared_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> sheared = Image.shear!(image, 0.5, 0.0)
      iex> Image.shape(sheared)
      {15, 10, 3}

  """
  @doc subject: "Distortion"

  @spec shear!(
          image :: Vimage.t(),
          sx :: number(),
          sy :: number(),
          options :: Options.Affine.affine_options()
        ) ::
          Vimage.t() | no_return()

  def shear!(%Vimage{} = image, sx, sy, options \\ []) do
    case shear(image, sx, sy, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  if match?({:module, _module}, Code.ensure_compiled(Nx)) do
    @default_shape :hwb

    @doc """
    Converts an image into an [Nx](https://hex.pm/packages/nx)
    tensor.

    ### Arguments

    * `image` is any `t:Vix.Vips.Image.t/0`.

    * `options` is a keyword list of options.

    ### Options

    * `:shape` determines how the tensor is shaped. The valid
      values are:

      * `:hwb` or `:hwc` which leaves the tensor unchanged with
        the underlying data in `{height, width, bands}` shape.
        This is the default action.

      * `:whc` or `:whb` which transposes the tensor to
        `width, height, bands` order. This materialises a
        copy of the data.

    ### Returns

    * `{:ok, tensor)` where tensor is an `t:Nx.Tensor.t/0` tensor
      suitable for use in the `Nx` library, or

    * `{:error, reason}`.

    ### Note

    * The image type, `t:Vix.Vips.Image.t/0` stores data in
      `{width, height, band}` format. However when the data is converted
      into an `t:Nx.Tensor.t/0` the data is written in `{height, width, band}`
      format.

    ### Example

        iex> {:ok, image} = Vix.Vips.Operation.black(3, 3)
        iex> Image.to_nx(image, backend: Nx.BinaryBackend)
        {:ok,
          Nx.tensor([[[0], [0], [0]], [[0], [0], [0]], [[0], [0], [0]]],
            type: {:u, 8}, names: [:height, :width, :bands], backend: Nx.BinaryBackend)}

    """

    @doc subject: "Matrix", since: "0.5.0"

    @spec to_nx(image :: Vimage.t(), options :: Keyword.t()) ::
            {:ok, Nx.Tensor.t()} | {:error, error()}

    def to_nx(%Vimage{} = image, options \\ []) do
      with {:ok, to_shape, options} <- validate_nx_options(options),
           {:ok, tensor} <- VipsImage.write_to_tensor(image) do
        %Vix.Tensor{data: binary, type: type, shape: shape} = tensor

        # write_to_tensor writes in height, width, bands format.
        hwc_tensor =
          binary
          |> Nx.from_binary(type, options)
          |> Nx.reshape(shape, names: [:height, :width, :bands])

        if to_shape in [:hwc, :hwb] do
          {:ok, hwc_tensor}
        else
          {:ok, Nx.transpose(hwc_tensor, axes: [1, 0, 2])}
        end
      end
    end

    # Options are checked before Nx sees them: Nx raises for an unknown
    # key and for a backend module that does not exist.
    defp validate_nx_options(options) do
      {to_shape, options} = Keyword.pop(options, :shape, @default_shape)

      if to_shape in [:hwc, :hwb, :whc, :whb] do
        validate_nx_backend_options(to_shape, options)
      else
        invalid_nx_shape_error(to_shape)
      end
    end

    defp validate_nx_backend_options(to_shape, options) do
      invalid = Enum.find(options, &invalid_nx_option?/1)

      if is_nil(invalid) do
        {:ok, to_shape, options}
      else
        {:error,
         %Image.Error{
           reason: :invalid_option,
           operation: :to_nx,
           value: invalid,
           message: "Invalid option or option value: #{inspect(invalid)}"
         }}
      end
    end

    defp invalid_nx_option?({:backend, backend}) do
      not nx_backend?(backend)
    end

    defp invalid_nx_option?(_option) do
      true
    end

    defp nx_backend?({module, backend_options}) when is_list(backend_options) do
      nx_backend?(module)
    end

    defp nx_backend?(module) when is_atom(module) do
      Code.ensure_loaded?(module) and function_exported?(module, :from_binary, 3)
    end

    defp nx_backend?(_other) do
      false
    end

    defp invalid_nx_shape_error(shape) do
      message =
        "Invalid shape. Allowable shapes are :whb, :whc, :hwc and :hwb. Found #{inspect(shape)}"

      {:error,
       %Image.Error{
         reason: :invalid_option,
         operation: :to_nx,
         value: {:shape, shape},
         message: message
       }}
    end

    @doc """
    Converts an image into an [Nx](https://hex.pm/packages/nx)
    tensor.

    ### Arguments

    * `image` is any `t:Vix.Vips.Image.t/0`.

    * `options` is a keyword list of options.

    ### Options

    * `:shape` determines how the tensor is shaped. The valid
      values are:

      * `:hwb` or `:hwc` which leaves the tensor unchanged with
        the underlying data in `{height, width, bands}` shape.
        This is the default action.

      * `:whc` or `:whb` which transposes the tensor to
        `width, height, bands` order. This materialises a
        copy of the data.

    ### Returns

    * `tensor` where tensor is an `t:Nx.Tensor.t/0` tensor
      suitable for use in the `Nx` library, or

    * raises an exception.

    ### Note

    * The image type, `t:Vix.Vips.Image.t/0` stores data in
      `{width, height, band}` format. However when the data is converted
      into an `t:Nx.Tensor.t/0` the data is written in `{height, width, band}`
      format.

    ### Example

        iex> {:ok, image} = Vix.Vips.Operation.black(3, 3)
        iex> Image.to_nx!(image, backend: Nx.BinaryBackend)
        Nx.tensor([[[0], [0], [0]], [[0], [0], [0]], [[0], [0], [0]]],
          type: {:u, 8}, names: [:height, :width, :bands], backend: Nx.BinaryBackend)

    """
    @doc subject: "Matrix", since: "0.27.0"

    @spec to_nx!(image :: Vimage.t(), options :: Keyword.t()) ::
            Nx.Tensor.t() | no_return()

    def to_nx!(%Vimage{} = image, options \\ []) do
      case to_nx(image, options) do
        {:ok, tensor} -> tensor
        {:error, reason} -> raise Image.Error, reason
      end
    end

    @doc """
    Converts an [Nx](https://hex.pm/packages/nx) tensor
    into an image.

    ### Arguments

    * `tensor` is any three dimensional `t:Nx.Tensor.t/0`.

    * `options` is a keyword list of options. For valid
      options see `Nx.from_binary/2`.

    ### Returns

    * `{:ok, image}`, or

    * `{:error, reason}`.

    ### Notes

    In order to convert a tensor into an image it must
    satisfy these constraints:

    * It must have three dimensions.

    * It must have a tensor type that is compatible
      with `libvips` (most tensors will satisfy this
      requirement other than tensors whose type is complex).

    * The data is interpreted in `{height, width, bands}` order
      unless the first axis is named `:width`, in which case the
      tensor is transposed from its `{width, height, bands}` order
      before conversion. Unnamed tensors are assumed to be in
      `{height, width, bands}` order.

    ### Example

        iex> {:ok, image} = Vix.Vips.Operation.black(3, 3)
        iex> {:ok, tensor} = Image.to_nx(image)
        iex> {:ok, _image_2} = Image.from_nx(tensor)

    """
    @doc subject: "Matrix", since: "0.5.0"

    @spec from_nx(tensor :: Nx.Tensor.t()) :: {:ok, Vimage.t()} | {:error, error()}
    def from_nx(tensor) when is_struct(tensor, Nx.Tensor) do
      tensor = narrow_64bit_integers(tensor)

      with {:ok, tensor_format} <- Image.BandFormat.image_format_from_nx(tensor) do
        case Nx.shape(tensor) do
          {_, _, bands} when bands in 1..5 ->
            hwc_tensor = transpose_to_hwc(tensor)
            {height, width, bands} = Nx.shape(hwc_tensor)
            binary = Nx.to_binary(hwc_tensor)
            VipsImage.new_from_binary(binary, width, height, bands, tensor_format)

          shape ->
            shape_error(:from_nx, shape)
        end
      end
    end

    # libvips has no 64-bit integer band format. 64-bit integer tensors
    # (Nx's default integer type) are narrowed to 32 bits so that the
    # tensor binary matches the byte width libvips will read.
    defp narrow_64bit_integers(tensor) do
      case Nx.type(tensor) do
        {:s, 64} -> Nx.as_type(tensor, {:s, 32})
        {:u, 64} -> Nx.as_type(tensor, {:u, 32})
        _other -> tensor
      end
    end

    # A tensor whose first axis is named :width is in
    # {width, height, bands} order and is transposed to the
    # {height, width, bands} order that libvips requires. Unnamed
    # tensors are assumed to already be in {height, width, bands}
    # order, which is the common convention for image tensors.
    defp transpose_to_hwc(tensor) do
      case Nx.names(tensor) do
        [:width, _, _] -> Nx.transpose(tensor, axes: [1, 0, 2])
        _other -> tensor
      end
    end

    @doc """
    Converts an [Nx](https://hex.pm/packages/nx) tensor
    into an image or raises an exception.

    ### Arguments

    * `tensor` is any three dimensional `t:Nx.Tensor.t/0`.

    ### Returns

    * `image`, or

    * raises an exception.

    ### Notes

    In order to convert a tensor into an image it must
    satisfy these constraints:

    * It must have three dimensions.

    * It must have a tensor type that is compatible
      with `libvips` (most tensors will satisfy this
      requirement other than tensors whose type is complex).

    * The data is interpreted in `{height, width, bands}` order
      unless the first axis is named `:width`, in which case the
      tensor is transposed from its `{width, height, bands}` order
      before conversion. Unnamed tensors are assumed to be in
      `{height, width, bands}` order.

    ### Example

        iex> {:ok, image} = Vix.Vips.Operation.black(3, 3)
        iex> {:ok, tensor} = Image.to_nx(image)
        iex> image_2 = Image.from_nx!(tensor)
        iex> Image.shape(image_2)
        {3, 3, 1}

    """
    @doc subject: "Matrix", since: "0.47.0"

    @spec from_nx!(tensor :: Nx.Tensor.t()) :: Vimage.t() | no_return()
    def from_nx!(tensor) when is_struct(tensor, Nx.Tensor) do
      case from_nx(tensor) do
        {:ok, image} -> image
        {:error, reason} -> raise Image.Error, reason
      end
    end

    defp shape_error(operation, shape) do
      message =
        "The tensor must have the shape {height, width, bands} with bands between " <>
          "1 and 5. Found shape #{inspect(shape)}."

      {:error,
       %Image.Error{
         reason: :invalid_tensor_shape,
         operation: operation,
         value: shape,
         message: message
       }}
    end
  end

  @doc """
  Performs a warp perspective transformation on an
  image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `source` is a list of four 2-tuples representing the
    four corners of the subject-of-interest in `image`.

  * `destination` is a list of four 2-tuples representing the
    four corners of the destination image into which the
    subject-of-interest is transformed.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear` (the default), `:bicubic`,
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Mapim.interpolate/0` for more information
    about the available options.

  * `:background` defines the color of any generated background
    pixels. This can be specified as a single integer which will
    be applied to all bands, or a list of integers representing
    the color for each band. The color can also be supplied as a
    CSS color name as a string or atom (for example
    `:misty_rose`), a hex string, or `:average`. Wrap it as
    `{color, opacity: o}` for a transparent or semi-transparent fill.
    See `Image.Pixel.to_pixel/2` for the full range of accepted
    color forms.

    If omitted, `libvips`' native all-zeros fill is used:
    transparent for images with an alpha band, black otherwise.

  * `:extend_mode` controls how the one-pixel fringe just beyond
    the warped content edge is synthesized during interpolation.
    The uncovered canvas is always filled with `:background`. The
    values are `:background` (the default), which blends the
    fringe toward the `:background` color, and `:copy`, which
    clamps it to the nearest content pixel (useful when the warped
    content covers the whole output). See `Image.affine/3` for
    more detail.

  ## Transparent backgrounds

  An alpha band passes through the warp. A partially transparent
  `:background` is reproduced exactly. The one exception is a
  *fully* transparent fill (`opacity: 0`) with non-zero color bands:
  color cannot be recovered from under zero alpha, so it is
  rendered as transparent black rather than the declared color.

  ### Notes

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, warped_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(100, 100, color: :white)
      iex> source = [{20, 10}, {90, 30}, {90, 90}, {10, 80}]
      iex> destination = [{0, 0}, {100, 0}, {100, 100}, {0, 100}]
      iex> {:ok, warped} = Image.warp_perspective(image, source, destination)
      iex> Image.shape(warped)
      {100, 100, 3}

  """
  @doc subject: "Distortion", since: "0.28.0"

  @spec warp_perspective(
          Vimage.t(),
          source :: quadrilateral(),
          destination :: quadrilateral(),
          Options.Mapim.t()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def warp_perspective(%Vimage{} = image, source, destination, options \\ []) do
    validated = Options.Mapim.validate_options(image, options)

    transform = transform_matrix(image, source, destination)

    with {:ok, options} <- Image.Error.put_operation(validated, :warp_perspective),
         {:ok, transform_map} <- Image.Error.put_operation(transform, :warp_perspective) do
      mapim(image, transform_map, options)
    end
  end

  @doc """
  Performs a warp perspective transformation on an
  image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `source` is a list of four 2-tuples representing the
    four corners of the subject-of-interest in `image`.

  * `destination` is a list of four 2-tuples representing the
    four corners of the destination image into which the
    subject-of-interest is transformed.

  * `options` is a keyword list of options. See
    `Image.warp_perspective/4`.

  ### Returns

  * `warped_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(100, 100, color: :white)
      iex> source = [{20, 10}, {90, 30}, {90, 90}, {10, 80}]
      iex> destination = [{0, 0}, {100, 0}, {100, 100}, {0, 100}]
      iex> warped = Image.warp_perspective!(image, source, destination)
      iex> Image.shape(warped)
      {100, 100, 3}

  """
  @doc subject: "Distortion", since: "0.28.0"

  @spec warp_perspective!(
          Vimage.t(),
          source :: quadrilateral(),
          destination :: quadrilateral(),
          Options.Mapim.t()
        ) ::
          Vimage.t() | no_return()

  def warp_perspective!(image, from, to, options \\ []) do
    case warp_perspective(image, from, to, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Performs a warp perspective transformation on an
  image to straighten its perspective.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `source` is a list of four 2-tuples representing the
    four corners of the subject-of-interest in `image`.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear` (the default), `:bicubic`,
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Mapim.interpolate/0` for more information
    about the available options.

  * `:background` defines the color of any generated background
    pixels. This can be specified as a single integer which will
    be applied to all bands, or a list of integers representing
    the color for each band. The color can also be supplied as a
    CSS color name as a string or atom (for example
    `:misty_rose`), a hex string, or `:average`. Wrap it as
    `{color, opacity: o}` for a transparent or semi-transparent fill.
    If omitted, `libvips`' native all-zeros fill is used:
    transparent for images with an alpha band, black otherwise.
    See `Image.Pixel.to_pixel/2` for the full range of accepted
    color forms and
    `Image.warp_perspective/4` for how transparent backgrounds
    are handled.

  The one-pixel antialiased fringe along the warped content edge
  blends toward `:background` by default. See `Image.warp_perspective/4`
  for the `:extend_mode` option.

  ### Returns

  * `{:ok, destination, straightened_image}`, or

  * `{:error, reason}`.

  ### Notes

  * The returned `destination` is a four element list of
    2-tuples representing the four points to which the `source`
    points were transformed. `destination` can be passed as
    a parameter to `Image.crop/2` to crop the transformed image
    to the subject-of-interest that was warped.

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Example

      iex> image = Image.new!(100, 100, color: :white)
      iex> source = [{20, 10}, {90, 30}, {90, 90}, {10, 80}]
      iex> {:ok, destination, straightened} = Image.straighten_perspective(image, source)
      iex> destination
      [{20, 10}, {90, 10}, {90, 80}, {20, 80}]
      iex> Image.shape(straightened)
      {100, 100, 3}

  """
  @doc subject: "Distortion", since: "0.28.0"

  @spec straighten_perspective(
          Vimage.t(),
          source :: quadrilateral(),
          Options.Mapim.t()
        ) ::
          {:ok, quadrilateral(), Vimage.t()} | {:error, error()}

  def straighten_perspective(%Vimage{} = image, source, options \\ []) do
    case source do
      [{sx1, sy1}, {sx2, _sy2}, {_sx3, _sy3}, {_sx4, sy4}] ->
        destination = [{sx1, sy1}, {sx2, sy1}, {sx2, sy4}, {sx1, sy4}]

        case warp_perspective(image, source, destination, options) do
          {:ok, warped} -> {:ok, destination, warped}
          other -> other
        end

      other ->
        {:error, invalid_quadrilateral_error(other)}
    end
  end

  @doc """
  Performs a warp perspective transformation on an
  image to straighten its perspective or raises an
  exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `source` is a list of four 2-tuples representing the
    four corners of the subject-of-interest in `image`.

  * `options` is a keyword list of options. See
    `Image.straighten_perspective/3`.

  ### Returns

  * `straightened_image`, or

  * raises an exception.

  ### Notes

  * The returned `destination` is a four element list of
    2-tuples representing the four points to which the `source`
    points were transformed. `destination` can be passed as
    a parameter to `Image.crop/2` to crop the transformed image
    to the subject-of-interest that was warped.

  ### Example

      iex> image = Image.new!(100, 100, color: :white)
      iex> source = [{20, 10}, {90, 30}, {90, 90}, {10, 80}]
      iex> straightened = Image.straighten_perspective!(image, source)
      iex> Image.shape(straightened)
      {100, 100, 3}

  """
  @doc subject: "Distortion", since: "0.28.0"

  @spec straighten_perspective!(
          Vimage.t(),
          source :: quadrilateral(),
          Options.Mapim.t()
        ) ::
          Vimage.t() | no_return()

  def straighten_perspective!(%Vimage{} = image, source, options \\ []) do
    case straighten_perspective(image, source, options) do
      {:ok, _destination, warped} -> warped
      {:error, reason} -> raise Image.Error, reason
    end
  end

  defp invalid_quadrilateral_error(source) do
    message =
      "source must be a list of four {x, y} tuples describing a quadrilateral. " <>
        "Found #{inspect(source)}"

    %Image.Error{
      reason: :invalid_quadrilateral,
      operation: :straighten_perspective,
      value: source,
      message: message
    }
  end

  @doc """
  Distorts an image using [Shepards algorithm](https://legacy.imagemagick.org/Usage/distorts/#shepards).

  Shepard’s distortion moves (or smudges) a given
  source point to a destination point.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `source` is a list of 2-tuples representing the source
     points in `image`.

  * `destination` is a list of 2-tuples representing the
    the destination points into which the
    image is transformed.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear`, `:bicubic` (the default),
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Mapim.interpolate/0` for more information
    about the available options.

  * `:background` defines the color of pixels whose mapped coordinates
    fall outside the source image. This can be specified as a single
    integer applied to all bands, or a list of integers representing
    the color for each band. The color can also be supplied as a CSS
    color name as a string or atom (for example `:misty_rose`), a hex
    string, or `:average`. Wrap it as `{color, opacity: o}` for a
    transparent or semi-transparent fill. See
    `Image.Pixel.to_pixel/2` for the full range of accepted color
    forms.

    If omitted, `libvips`' native all-zeros fill is used: transparent
    for images with an alpha band, black otherwise.

  * `:extend_mode` controls how the one-pixel fringe just beyond the
    source edge is synthesized during interpolation. The values are
    `:background` (the default), which blends the fringe toward the
    background, and `:copy`, which clamps it to the nearest source
    pixel. Pixels mapped farther outside the source still use
    `:background`.

  ## Transparent backgrounds

  An alpha band passes through the transformation. A partially
  transparent `:background` is reproduced exactly. The one exception
  is a *fully* transparent fill (`opacity: 0`) with non-zero color bands:
  color cannot be recovered from under zero alpha, so it is rendered as
  transparent black rather than the declared color.

  ### Notes

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, distorted_image}`, or

  * `{:error, reason}`.

  ### Example

  In this example the points around `{30,11}` are distorted to `{20,11}` and
  `{48, 29}` to `{58,29}`.

        iex> koala = Image.open!("./test/support/images/koala.gif")
        iex> {:ok, _distorted} = Image.distort(koala, [{30, 11}, {48, 29}], [{20,11}, {58,29}])

  """
  @doc subject: "Distortion", since: "0.57.0"

  @spec distort(
          image :: Vimage.t(),
          source :: list(point()),
          destination :: list(point()),
          options :: Options.Mapim.t()
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def distort(image, source, destination, options \\ [])

  def distort(%Vimage{} = image, [_ | _] = source, [_ | _] = destination, options)
      when length(source) == length(destination) do
    use Image.Math

    options = Keyword.put_new(options, :interpolate, :bicubic)
    validated = Options.Mapim.validate_options(image, options)

    with {:ok, options} <- Image.Error.put_operation(validated, :distort),
         :ok <- validate_points(source, destination),
         {:ok, index} <- Operation.xyz(Image.width(image), Image.height(image)),
         {deltas, weights} = distortion_weights(index, Enum.zip(source, destination)),
         {:ok, delta_sum} <- Operation.sum(deltas),
         {:ok, weight_sum} <- Operation.sum(weights) do
      mapim(image, index + delta_sum / weight_sum, options)
    end
  end

  def distort(%Vimage{} = _image, source, destination, _options) do
    {:error, invalid_points_error(source, destination)}
  end

  # Each control point pulls the pixels near its destination towards its
  # source, weighted by the inverse square of the distance. The weights
  # and the weighted displacements are lazy libvips images built from the
  # index image, so building them cannot fail.
  defp distortion_weights(index, couples) do
    use Image.Math

    Enum.reduce(couples, {[], []}, fn {{p1x, p1y}, {p2x, p2y}}, {deltas, weights} ->
      diff = index - [p2x, p2y]
      distance = diff[0] ** 2 + diff[1] ** 2

      weight = Image.if_then_else!(distance < 1.0, 1.0, 1.0 / distance)
      delta = weight * [p1x - p2x, p1y - p2y]

      {[delta | deltas], [weight | weights]}
    end)
  end

  defp validate_points(source, destination) do
    if Enum.all?(source, &point?/1) and Enum.all?(destination, &point?/1) do
      :ok
    else
      {:error, invalid_points_error(source, destination)}
    end
  end

  defp point?({x, y}) when is_number(x) and is_number(y) do
    true
  end

  defp point?(_other) do
    false
  end

  defp invalid_points_error(source, destination) do
    %Image.Error{
      reason: :invalid_argument,
      operation: :distort,
      value: {source, destination},
      message:
        "Invalid source and destination points #{inspect({source, destination})}. " <>
          "Must be non-empty lists of {x, y} points of the same length."
    }
  end

  @doc """
  Returns a transformation matrix for a given
  image, source quadrilateral and desintation quadrilateral.

  A transformation matrix when applied to an image
  (using, for example, `Image.map/2`) maps pixels from
  the source persecptive to the destination perspective.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `source` is a list of four 2-tuples representing the
    four corners of the subject-of-interest in `image`.

  * `destination` is a list of four 2-tuples representing the
    four corners of the destination image into which the
    subject-of-interest is transformed.

  ### Returns

  * `{:ok, transform_matrix}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(100, 100, color: :white)
      iex> source = [{20, 10}, {90, 30}, {90, 90}, {10, 80}]
      iex> destination = [{0, 0}, {100, 0}, {100, 100}, {0, 100}]
      iex> {:ok, matrix} = Image.transform_matrix(image, source, destination)
      iex> Image.shape(matrix)
      {100, 100, 2}

  """
  @doc subject: "Distortion", since: "0.28.0"

  @spec transform_matrix(
          Vimage.t(),
          source :: quadrilateral(),
          destination :: quadrilateral()
        ) ::
          {:ok, transform_matrix :: Vimage.t()} | {:error, error()}

  def transform_matrix(image, source, destination) do
    with {:ok, [{sx1, sy1}, {sx2, sy2}, {sx3, sy3}, {sx4, sy4}]} <-
           validate_quadrilateral(source, "source"),
         {:ok, [{dx1, dy1}, {dx2, dy2}, {dx3, dy3}, {dx4, dy4}]} <-
           validate_quadrilateral(destination, "destination"),
         :ok <- validate_not_degenerate(source, destination) do
      coefficients = [
        [dx1, dy1, 1, 0, 0, 0, -dx1 * sx1, -dy1 * sx1],
        [dx2, dy2, 1, 0, 0, 0, -dx2 * sx2, -dy2 * sx2],
        [dx3, dy3, 1, 0, 0, 0, -dx3 * sx3, -dy3 * sx3],
        [dx4, dy4, 1, 0, 0, 0, -dx4 * sx4, -dy4 * sx4],
        [0, 0, 0, dx1, dy1, 1, -dx1 * sy1, -dy1 * sy1],
        [0, 0, 0, dx2, dy2, 1, -dx2 * sy2, -dy2 * sy2],
        [0, 0, 0, dx3, dy3, 1, -dx3 * sy3, -dy3 * sy3],
        [0, 0, 0, dx4, dy4, 1, -dx4 * sy4, -dy4 * sy4]
      ]

      values = [sx1, sx2, sx3, sx4, sy1, sy2, sy3, sy4]

      case solve_linear_system(coefficients, values) do
        {:ok, homography} ->
          generate_map(Image.width(image), Image.height(image), homography)

        :singular ->
          {:error, degenerate_quadrilateral_error(source, destination)}
      end
    end
  end

  defp validate_quadrilateral([{x1, y1}, {x2, y2}, {x3, y3}, {x4, y4}] = quadrilateral, _name)
       when is_number(x1) and is_number(y1) and is_number(x2) and is_number(y2) and
              is_number(x3) and is_number(y3) and is_number(x4) and is_number(y4) do
    {:ok, quadrilateral}
  end

  defp validate_quadrilateral(other, name) do
    {:error,
     %Image.Error{
       reason: :invalid_quadrilateral,
       operation: :transform_matrix,
       value: other,
       message:
         "Invalid #{name} quadrilateral #{inspect(other)}. " <>
           "Must be a list of four {x, y} points."
     }}
  end

  defp generate_map(width, height, homography) do
    with {:ok, index} <- Operation.xyz(width, height) do
      map_index(index, homography)
    end
  end

  defp map_index(index, [t0, t1, t2, t3, t4, t5, t6, t7]) do
    use Image.Math

    x =
      (
        t = index * [t0, t1]
        x_a = t[0] + t[1] + t2

        t = index * [t6, t7]
        x_b = t[0] + t[1] + 1

        x_a / x_b
      )

    y =
      (
        t = index * [t3, t4]
        y_a = t[0] + t[1] + t5

        t = index * [t6, t7]
        y_b = t[0] + t[1] + 1

        y_a / y_b
      )

    Operation.bandjoin([x, y])
  end

  # Solves the square system `coefficients · x = values` by Gaussian
  # elimination with partial pivoting. A pivot that is negligible next to
  # the largest coefficient means there is no unique solution, which for a
  # homography means three of the four corners lie on one line.
  defp solve_linear_system(coefficients, values) do
    rows =
      Enum.zip_with(coefficients, values, fn row, value ->
        Enum.map(row ++ [value], &(&1 * 1.0))
      end)

    tolerance = largest_coefficient(coefficients) * 1.0e-10

    with {:ok, pivot_rows} <- forward_eliminate(rows, tolerance, []) do
      {:ok, back_substitute(pivot_rows)}
    end
  end

  defp largest_coefficient(coefficients) do
    coefficients
    |> List.flatten()
    |> Enum.map(&abs/1)
    |> Enum.max()
  end

  defp forward_eliminate([], _tolerance, pivot_rows) do
    {:ok, pivot_rows}
  end

  defp forward_eliminate(rows, tolerance, pivot_rows) do
    {[pivot | _] = pivot_row, index} =
      rows
      |> Enum.with_index()
      |> Enum.max_by(fn {[leading | _], _index} -> abs(leading) end)

    if abs(pivot) <= tolerance do
      :singular
    else
      remaining =
        rows
        |> List.delete_at(index)
        |> Enum.map(&eliminate(&1, pivot_row))

      forward_eliminate(remaining, tolerance, [pivot_row | pivot_rows])
    end
  end

  # Subtracts the multiple of the pivot row that zeroes the row's leading
  # coefficient, and drops that column.
  defp eliminate([leading | row], [pivot | pivot_row]) do
    factor = leading / pivot
    Enum.zip_with(row, pivot_row, fn value, pivot_value -> value - factor * pivot_value end)
  end

  # The pivot rows arrive last pivot first, each holding its pivot, the
  # coefficients of the unknowns after it and the right-hand side, so
  # each row resolves one more unknown from those already solved.
  defp back_substitute(pivot_rows) do
    Enum.reduce(pivot_rows, [], fn [pivot | rest], solution ->
      {coefficients, [value]} = Enum.split(rest, -1)

      known =
        coefficients
        |> Enum.zip_with(solution, &(&1 * &2))
        |> Enum.sum()

      [(value - known) / pivot | solution]
    end)
  end

  defp validate_not_degenerate(source, destination) do
    if collinear_corners?(source) or collinear_corners?(destination) do
      {:error, degenerate_quadrilateral_error(source, destination)}
    else
      :ok
    end
  end

  # True when any three of the four corners lie on one line, which leaves
  # no perspective transform to or from the quadrilateral. Twice the area
  # of each corner triangle is compared with the square of the
  # quadrilateral's extent so the test does not depend on its size.
  defp collinear_corners?(corners) do
    tolerance = :math.pow(corner_extent(corners), 2) * 1.0e-10

    Enum.any?(0..3, fn index ->
      [{x1, y1}, {x2, y2}, {x3, y3}] = List.delete_at(corners, index)
      abs((x2 - x1) * (y3 - y1) - (y2 - y1) * (x3 - x1)) <= tolerance
    end)
  end

  defp corner_extent(corners) do
    {xs, ys} = Enum.unzip(corners)
    max(Enum.max(xs) - Enum.min(xs), Enum.max(ys) - Enum.min(ys))
  end

  defp degenerate_quadrilateral_error(source, destination) do
    %Image.Error{
      reason: :degenerate_quadrilateral,
      operation: :transform_matrix,
      value: {source, destination},
      message:
        "No perspective transform maps #{inspect(source)} to #{inspect(destination)}. " <>
          "Three of the four points of a quadrilateral lie on one line."
    }
  end

  if match?({:module, _module}, Code.ensure_compiled(Nx)) do
    # Known limitation: the eVision interop assumes a 3-band sRGB
    # image (enforced by validate_transferable_image/1). Supporting
    # alpha bands and non-sRGB interpretations in the channel-order
    # conversion is future work.

    if Code.ensure_loaded?(Evision) do
      @doc """
      Converts an `Image` image to an `t:Evision.Mat.t/0` image.

      Note that only images with 3 bands can be transferred
      to `eVision`.

      ### Arguments

      * `image` is any `t:Vix.Vips.Image.t/0`.

      * `convert_to_bgr` is a boolean indicating if the
        color order should be converted from `RGB` to `BGR`
        which is the normal channel layout for OpenCV. The
        default is `true`.

      ### Returns

      * `{:ok, evision_image}`, or

      * `{:error, reason}`.

      ### Notes

      * `Image` images have the shape `{width, height, bands}`
        whereas `Evision` images have the shape `{height, width, bands}`
        so this function relabels the axes to match.

      * `Image` data is arranged as `rgb` data elements whereas
        `Evision` requires the data to be in `bgr` order. This function
        also reorders the data appropriately.

      ### Example

          iex> image = Image.new!(4, 4, color: :red)
          iex> {:ok, mat} = Image.to_evision(image)
          iex> match?(%Evision.Mat{}, mat)
          true

      """

      @doc subject: "Matrix", since: "0.9.0"

      @spec to_evision(image :: Vimage.t(), convert_to_bgr :: boolean()) ::
              {:ok, Evision.Mat.t()} | {:error, error()}

      def to_evision(%Vimage{} = image, convert_to_bgr \\ true) do
        with {:ok, tensor} <- to_nx(image),
             {width, height, bands} <- validate_transferable_image(image),
             from_nx = Evision.Mat.from_nx(tensor, {height, width, bands}),
             {:ok, mat} <- evision_result(from_nx, :to_evision),
             {:ok, mat} <- evision_result(Evision.Mat.last_dim_as_channel(mat), :to_evision) do
          maybe_convert_to_bgr(mat, convert_to_bgr)
        end
      end

      defp maybe_convert_to_bgr(mat, convert_to_bgr) when convert_to_bgr in [false, nil] do
        {:ok, mat}
      end

      defp maybe_convert_to_bgr(mat, _convert_to_bgr) do
        mat
        |> Evision.cvtColor(Evision.Constant.cv_COLOR_RGB2BGR())
        |> evision_result(:to_evision)
      end

      @doc """
      Converts to an `Image` image from an `t:Evision.Mat.t/0` image.

      ### Arguments

      * `evision_image` is any `t:Evision.Mat.t/0` image.

      ### Returns

      * `{:ok, image}`, or

      * `{:error, reason}`.

      ### Notes

      * `Image` images have the shape `{width, height, bands}`
        whereas `Evision` images have the shape `{height, width, bands}`
        so this function relabels the axes to match.

      * `Image` data is arranged as `rgb` data elements whereas
        `Evision` requires the data to be in `bgr` order. This function
        also reorders the data appropriately.

      ### Example

          iex> mat = Evision.imread("./test/support/images/Kip_small.jpg")
          iex> {:ok, image} = Image.from_evision(mat)
          iex> Image.shape(image)
          {300, 328, 3}

      """

      @doc subject: "Matrix", since: "0.9.0"

      @spec from_evision(evision_image :: Evision.Mat.t()) ::
              {:ok, Vimage.t()} | {:error, error()}

      def from_evision(%Evision.Mat{} = evision_image) do
        rgb = Evision.cvtColor(evision_image, Evision.Constant.cv_COLOR_BGR2RGB())

        with {:ok, mat} <- evision_result(rgb, :from_evision),
             {:ok, tensor} <- evision_result(Evision.Mat.to_nx(mat), :from_evision) do
          tensor_to_image(tensor)
        end
      end

      defp tensor_to_image(tensor) do
        case Nx.shape(tensor) do
          {height, width, bands} when bands in 1..5 ->
            tensor
            |> Nx.reshape({height, width, bands}, names: [:height, :width, :bands])
            |> from_nx()

          shape ->
            shape_error(:from_evision, shape)
        end
      end

      # eVision returns a bare message when it fails. It is wrapped as
      # libvips messages are, so callers always receive an Image.Error.
      defp evision_result({:error, message}, operation) do
        {:error, Image.Error.wrap(message, operation: operation)}
      end

      defp evision_result(result, _operation) do
        {:ok, result}
      end
    end

    if Code.ensure_loaded?(Kino) do
      @doc """
      Transfers an image to Kino for display
      in a livebook.

      ### Arguments

      * `image` is any `t:Vix.Vips.Image.t/0`.

      ### Returns

      * a `Kino.Image` struct, or

      * `{:error, reason}`.

      ### Example

          iex> image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
          iex> %Kino.Image{} = Image.to_kino(image)
          iex> match?(%Kino.Image{}, Image.to_kino(image))
          true

      """
      @doc subject: "Kino", since: "0.51.0"

      @spec to_kino(image :: Vimage.t()) :: Kino.Image.t() | {:error, error()}

      def to_kino(%Vimage{} = image) do
        with {:ok, srgb_image} <- Image.to_colorspace(image, :srgb),
             {:ok, u8_image} <- Image.cast(srgb_image, {:u, 8}),
             {:ok, nx_image} <- Image.to_nx(u8_image) do
          Kino.Image.new(nx_image)
        end
      end
    end
  end

  @doc """
  Applies a transformation matrix to an image.

  A transformation matrix is returned by
  `Image.transform_matrix/3`.

  `Image.warp_perspective/4` uses this function to
  apply a perspective transform to an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `transform_matrix` is a matrix returned by
    `Image.transform_matrix/3`.

  * `options` is a keyword list of options.

  ### Options

  * `:interpolate` selects the interpolator used to resample
    pixels: `:nearest`, `:bilinear` (the default), `:bicubic`,
    `:lbb`, `:nohalo` or `:vsqbs`. See
    `t:Image.Options.Mapim.interpolate/0` for more information
    about the available options.

  * `:background` defines the color of pixels whose mapped coordinates
    fall outside the source image. This can be specified as a single
    integer applied to all bands, or a list of integers representing
    the color for each band. The color can also be supplied as a CSS
    color name as a string or atom (for example `:misty_rose`), a hex
    string, or `:average`. Wrap it as `{color, opacity: o}` for a
    transparent or semi-transparent fill. See
    `Image.Pixel.to_pixel/2` for the full range of accepted color
    forms.

    If omitted, `libvips`' native all-zeros fill is used: transparent
    for images with an alpha band, black otherwise.

  * `:extend_mode` controls how the one-pixel fringe just beyond the
    source edge is synthesized during interpolation. The values are
    `:background` (the default), which blends the fringe toward the
    background, and `:copy`, which clamps it to the nearest source
    pixel. Pixels mapped farther outside the source still use
    `:background`.

  ## Transparent backgrounds

  An alpha band passes through the transformation. A partially
  transparent `:background` is reproduced exactly. The one exception
  is a *fully* transparent fill (`opacity: 0`) with non-zero color bands:
  color cannot be recovered from under zero alpha, so it is rendered as
  transparent black rather than the declared color.

  ### Notes

  * The gain map of an UltraHDR image is removed, so the result is
    written as an SDR image. See the
    [HDR and gain maps](hdr_and_gain_maps.md) guide.

  ### Returns

  * `{:ok, mapped_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 20, color: :red)
      iex> quadrilateral = [{0, 0}, {19, 0}, {19, 19}, {0, 19}]
      iex> {:ok, matrix} = Image.transform_matrix(image, quadrilateral, quadrilateral)
      iex> {:ok, mapped} = Image.map(image, matrix)
      iex> Image.shape(mapped)
      {20, 20, 3}

  """
  @doc subject: "Operation", since: "0.28.0"

  @spec map(Vimage.t(), Vimage.t(), Options.Mapim.t()) ::
          {:ok, Vimage.t()} | {:error, error()}
  def map(%Vimage{} = image, %Vimage{} = transformation_matrix, options \\ []) do
    with {:ok, options} <- Options.Mapim.validate_options(image, options) do
      mapim(image, transformation_matrix, options)
    end
  end

  @doc """
  Compare two images using a particular comparison metric
  returning a score indicating the similarity of the images and
  an image highlighting the differences between the two images.

  ### Arguments

  * `image_1` is any `t:Vix.Vips.Image.t/0`.

  * `image_2` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:metric` indicates which comparison metric to use. The default
    is `:ae`. The valid metrics are:

    * [:ae](https://en.wikipedia.org/wiki/Sum_of_absolute_differences) which returns
      the absolute number of pixels that are different between the two images.
      The returned value is conformed to the range of the underlying image format.
      Therefore the returned value is between `0.0` (images appear to be the same)
      and `1.0` (meaning the images appear completely different).

    * [:rmse](https://en.wikipedia.org/wiki/Root-mean-square_deviation) is the root
      mean square error. The returned value is conformed to the range of
      the underlying image format. Therefore the returned value is between `0.0`
      (images appear to be the same) and `1.0` (meaning the images appear
      completely different).

    * [:mse](https://en.wikipedia.org/wiki/Mean_squared_error) which
      is the mean squared error. The returned value is a float
      indicating how similar the images are. A value of
      `0.0` means the images are the same. The number itself it simply a
      measure of the error difference between images. A larger number means
      the two images are less similar but the number itself cannot be
      interpreted as a percentage value.

  * `:saturation` is a float between `0.0` and `1.0` that is applied to the
    base image when overlaying the difference image. This may help the difference
    pixels become more obvious. The default ia `1.0` meaning no change in
    saturation.

  * `:brightness` is a float between `0.0` and `1.0` that is applied to the
    base image when overlaying the difference image. This may help the difference
    pixels become more obvious. The default ia `1.0` meaning no change in
    brightness.

  * `:difference_color` is the color to be used for the pixels that are
    different between the two images. This can be specified as a single integer
    which will be applied to all bands, or a list of integers representing
    he color for each band. The color can also be supplied as a
    CSS color name as a string or atom. For example: `:misty_rose`.
    It can also be supplied as a hex string of the form `#rrggbb`. The default
    is `:red`.

  * `:difference_boost` is a float multiplier that is applied to the difference
    image. This has the effect of boosting the overall brightness of the difference
    pixels making them stand out more against the background image. The default
    is `1.5`.

  ### Notes

  * The images are conformed to the band format of the
    first image before comparison and cast up to the smallest common
    format.

  * If the images differ in size, the smaller image is enlarged
    to match the larger by adding zero pixels along the bottom and right.

  * If the number of bands differs, one of the images must have one band.
    In this case, an n-band image is formed from the one-band image by joining
    `n` copies of the one-band image together, and then the two n-band images
    are operated upon.

  * The two input images are cast up to the smallest common format.

  * The difference image always has an alpha band and is in the
    band format of `image_1`. It keeps the interpretation of
    `image_1` when that is `:srgb`, `:rgb16` or `:bw`. For any other
    interpretation, such as `:lab`, `:lch`, `:cmyk`, `:hsv` or
    `:scrgb`, the difference image is returned in sRGB, because
    libvips composites outside the sRGB family in sRGB.

  ### Returns

  * `{:ok, comparison_metric, difference_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: [100, 110, 120])
      iex> {:ok, metric, _difference_image} = Image.compare(image, image)
      iex> metric
      0.0

  """
  @doc since: "0.34.0"
  @doc subject: "Operation"

  @spec compare(
          image_1 :: Vimage.t(),
          image_2 :: Vimage.t(),
          options :: Options.Compare.compare_options()
        ) ::
          {:ok, number, Vimage.t()} | {:error, error()}
  def compare(%Vimage{} = image_1, %Vimage{} = image_2, options \\ []) when is_list(options) do
    with {:ok, image_1} <- Image.flatten(image_1),
         {:ok, image_2} <- Image.flatten(image_2),
         {:ok, options} <- Options.Compare.validate_options(image_1, options),
         {:ok, difference} <- image_difference(image_1, image_2),
         {:ok, metric} <- compare_by_metric(image_1, image_2, difference, options.metric),
         {:ok, composed_difference} <- compose_difference(image_1, difference, options) do
      {:ok, metric, composed_difference}
    end
  end

  # Mean square error
  # mse = ((a - b) ** 2).avg()

  defp compare_by_metric(_image_1, _image_2, difference, :mse) do
    with {:ok, squared} <- Math.pow(difference, 2) do
      Operation.avg(squared)
    end
  end

  # Root mean square error, fit to the range of
  # the band format and therefore in the range 0.0 to 1.0
  defp compare_by_metric(image_1, image_2, diff, :rmse) do
    with {:ok, mse} <- compare_by_metric(image_1, image_2, diff, :mse),
         {:ok, format_size} <- format_size(image_1) do
      rmse =
        mse
        |> :math.sqrt()
        |> Kernel./(format_size)

      {:ok, rmse}
    end
  end

  # Absolute error. Count the number of pixels that are
  # different between the two images forced into a 0,0 to
  # 1.0 range

  defp compare_by_metric(image_1, image_2, difference, :ae) do
    with {:ok, non_zero} <- Image.Math.not_equal(difference, 0),
         # A pixel differs when any of its bands do. Counting band 0
         # alone reported no difference whatever for two images that
         # differ only in, say, the blue band, which made the default
         # metric report a match for images that plainly do not match.
         {:ok, any_band} <- Operation.bandbool(non_zero, :VIPS_OPERATION_BOOLEAN_OR),
         {:ok, binary} <- VipsImage.write_to_binary(any_band),
         {:ok, non_zero_pixel_count} <- non_zero_pixel_count(binary) do
      image_1_size = Image.width(image_1) * Image.height(image_1)
      image_2_size = Image.width(image_2) * Image.height(image_2)

      {:ok, non_zero_pixel_count / max(image_1_size, image_2_size)}
    end
  end

  defp image_difference(image_1, image_2) do
    with {:ok, image_2} <- Operation.cast(image_2, Vix.Vips.Image.format(image_1)),
         {:ok, difference} <- Image.Math.subtract(image_1, image_2) do
      Operation.abs(difference)
    end
  end

  defp compose_difference(image, difference, options) do
    with {:ok, mask} <- difference_mask(difference, image),
         # A flat image of the difference colour in the base image's own
         # interpretation. The mask becomes the overlay's alpha band, so
         # the colour shows only where the images differ and no
         # conditional is needed.
         #
         # Using the difference as a per-band condition, as this did
         # before, applied each band of the colour only where that band
         # differed. Two neutral greys in Lab differ almost entirely in
         # `L`, so the `a` and `b` bands of the highlight colour were
         # dropped and the highlight came out grey rather than red.
         {:ok, color_image} <-
           new(image,
             color: options.difference_color,
             format: band_format(image),
             colorspace: colorspace(image)
           ),
         {:ok, color_difference} <-
           Image.Math.multiply(color_image, options.difference_boost),
         # Band arithmetic drops the interpretation, so a four-band CMYK
         # result comes back tagged sRGB and libvips then reads it as RGBA
         # and refuses the alpha band below. Restore it first.
         {:ok, color_difference} <-
           Operation.copy(color_difference,
             interpretation: Vix.Vips.Image.interpretation(image)
           ),
         # The colour is in the profile of the image already.
         {:ok, color_difference} <- ICCProfile.copy(color_difference, image),
         {:ok, alpha_difference} <- add_alpha(color_difference, mask),
         {:ok, saturated} <- saturation(image, options.saturation),
         {:ok, brightened} <- brightness(saturated, options.brightness),
         # `composite2/3` works out that a base needs an alpha band only
         # for the sRGB band counts: it pairs a three-band base with a
         # four-band overlay, but refuses a one-band base with a two-band
         # overlay. Adding the band here makes the counts match for every
         # interpretation.
         {:ok, base} <- ensure_alpha(brightened),
         {:ok, composed} <- compose(base, alpha_difference) do
      Operation.cast(composed, Vix.Vips.Image.format(image))
    end
  end

  defp ensure_alpha(image) do
    if has_alpha?(image) do
      {:ok, image}
    else
      add_alpha(image, :opaque)
    end
  end

  # The mask becomes the highlight's alpha band, so it must be zero
  # wherever the two images are identical. Colour-converting the
  # difference to greyscale does not guarantee that: a CMYK difference of
  # zero means "no ink", which converts to white and inverts the mask so
  # that unchanged pixels are the opaque ones.
  #
  # The largest absolute difference across the bands is zero exactly when
  # a pixel is unchanged, whatever the interpretation, and it stays in the
  # image's own numeric range, so a 16-bit comparison gets a 16-bit alpha
  # rather than an 8-bit one that would be 0.4% opaque.
  defp difference_mask(difference, image) do
    use Image.Math

    with {:ok, alpha_maximum} <-
           Image.Error.put_operation(Image.Pixel.alpha_for(image, :opaque), :compare) do
      # Each band's difference becomes a fraction of the largest
      # difference that band can hold, then the largest of those
      # fractions becomes the mask. Normalising per band rather than once
      # at the end matters wherever the bands have different ranges, which
      # is Lab and LCH: a change of 60 in `a` is a smaller share of its
      # range than a change of 60 in `L`.
      scales = Enum.map(band_maxima(image), &(alpha_maximum / &1))

      mask =
        difference
        |> split_bands()
        |> Enum.zip(scales)
        |> Enum.map(fn
          {band, 1.0} -> band
          {band, scale} -> Operation.linear!(band, [scale], [0.0])
        end)
        |> Enum.reduce(fn band, acc -> if_then_else!(acc > band, acc, band) end)

      Operation.cast(mask, Vix.Vips.Image.format(image))
    end
  end

  # The largest value each colour band can hold, and so the largest
  # difference two pixels can have in it, one entry per band.
  #
  # Integer and float RGB bands all share one range, but the other colour
  # spaces do not: Lab's `L` runs 0..100 while `a` and `b` run about ±128,
  # and the hue of LCH, OKLCh and CMC is an angle in degrees. The OKLab and
  # OKLCh ranges are the CSS Color 4 references, XYZ's is the D65 white,
  # and CMC's chroma reaches about 52 within sRGB. LabQ is decoded to Lab
  # for arithmetic. A hue difference is circular, so an `h` either side of
  # the 360 degree wrap reads as a large difference rather than the small
  # one it is. That errs towards showing a difference, which is the safer
  # direction for a comparison.
  defp band_maxima(image) do
    case Map.fetch(@color_space_band_maxima, colorspace(image)) do
      {:ok, maxima} -> maxima
      :error -> band_format_maxima(band_format(image), bands(image))
    end
  end

  defp band_format_maxima({:u, bits}, bands) do
    List.duplicate(:math.pow(2, bits) - 1, bands)
  end

  defp band_format_maxima({:s, bits}, bands) do
    List.duplicate(:math.pow(2, bits - 1) - 1, bands)
  end

  defp band_format_maxima({type, _bits}, bands) when type in [:f, :c] do
    List.duplicate(1.0, bands)
  end

  # `:rmse` scales the error into `0.0..1.0` by dividing by the number of
  # values a band can hold, which only exists for an integer format. A
  # float band has no fixed range, so dividing by `2 ** 32` returned an
  # answer around `1.0e-9` that read as a perfect match for images that
  # plainly differed, and a signed format matched no clause at all and
  # raised `CaseClauseError`.
  defp format_size(image) do
    case Image.BandFormat.nx_format(image) do
      {:ok, {integer, size}} when integer in [:u, :s] ->
        {:ok, round(:math.pow(2, size))}

      {:ok, {format, _size}} ->
        {:error,
         %Image.Error{
           reason: :unsupported_metric,
           operation: :compare,
           value: {:rmse, format},
           message:
             "The :rmse metric scales the error by the range of the band format, " <>
               "which a #{inspect(format)} format does not have. " <>
               "#{inspect(colorspace(image))} images use #{inspect(format)} bands. " <>
               "Use the :mse or :ae metric instead."
         }}

      {:error, reason} ->
        Image.Error.put_operation({:error, reason}, :compare)
    end
  end

  defp non_zero_pixel_count(binary) do
    count_of_different_pixels =
      for <<byte::integer-8-native <- binary>>, byte != 0, reduce: 0 do
        acc -> acc + 1
      end

    {:ok, count_of_different_pixels}
  end

  @doc """
  Returns a difference hash of an image, 64 bits long by default.

  Image hashes can be used to compare the similarity
  of images. See `Image.hamming_distance/3`.

  A `dhash` is a "difference hash" for a given image. This
  is a perceptual hash based on Neal Krawetz's dHash algorithm in
  a [Hacker Factor](http://www.hackerfactor.com/blog/index.php?/archives/529-Kind-of-Like-That.html)
  blog entry.

  The code is adapted from the Ruby implementation in
  [dhash-vips](https://github.com/Nakilon/dhash-vips).

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `hash_size_bits` is the size in bits of the returned hash.
    The default is `64`. The hash is computed on a square grid,
    so its size is `hash_size_bits` only when `sqrt(hash_size_bits)`
    is an integer; otherwise it is the square of the nearest integer
    to `sqrt(hash_size_bits)`.

  ### Returns

  * `{:ok, hash}` where `hash` is a binary when its size is a
    multiple of 8 bits and a bitstring otherwise, or

  * `{:error, reason}`.

  ### Example

        iex> {:ok, image} = Image.open("./test/support/images/Kamchatka-2019-8754.jpg")
        iex> Image.dhash(image)
        {:ok, <<227, 127, 61, 34, 206, 143, 156, 122>>}

  """
  @doc subject: "Metadata", since: "0.6.0"

  @spec dhash(image :: Vimage.t(), hash_size :: pos_integer()) ::
          {:ok, image_hash()} | {:error, error()}

  def dhash(image, hash_size_bits \\ 64)

  def dhash(%Vimage{} = image, hash_size_bits)
      when is_integer(hash_size_bits) and hash_size_bits > 0 do
    hash_size = round(:math.sqrt(hash_size_bits))

    with {:ok, convolution} <- Image.Matrix.image_from_matrix([[1.0, -1.0]]),
         {:ok, pixels} <- dhash_pixels(image, convolution, hash_size) do
      dhash = for <<_::7, v::1 <- pixels>>, into: <<>>, do: <<v::1>>
      {:ok, dhash}
    end
  end

  def dhash(%Vimage{} = _image, hash_size_bits) do
    invalid_argument(:dhash, "hash size", hash_size_bits, "a positive integer")
  end

  defp dhash_pixels(image, convolution, hash_size) do
    with {:ok, pixelated} <- pixelate_for_hash(image, hash_size),
         {:ok, integers} <- Operation.cast(pixelated, :VIPS_FORMAT_INT),
         {:ok, gradients} <- Operation.conv(integers, convolution),
         {:ok, cropped} <- crop(gradients, 1, 0, hash_size, hash_size),
         {:ok, increasing} <- Math.greater_than(cropped, 0),
         {:ok, bits} <- Math.divide(increasing, 255.0),
         {:ok, bytes} <- Operation.cast(bits, :VIPS_FORMAT_UCHAR) do
      VipsImage.write_to_binary(bytes)
    end
  end

  defp pixelate_for_hash(%Vimage{} = image, hash_size) do
    with {:ok, thumbnail} <- thumbnail(image, hash_size + 1, height: hash_size, resize: :force),
         {:ok, flattened} <- flatten(thumbnail),
         {:ok, grey} <- to_colorspace(flattened, :bw) do
      Operation.extract_band(grey, 0)
    end
  end

  @doc false
  def convert_binary_to_hash(binary) do
    for <<byte::integer-8-native <- binary>>, reduce: <<>> do
      acc ->
        <<_rest::bitstring-7, bit::bitstring>> = <<byte::integer-8-native>>
        <<acc::bitstring, bit::bitstring>>
    end
  end

  @doc """
  Returns the hamming distance of two images
  or two image hashes.

  A [hamming distance](https://en.wikipedia.org/wiki/Hamming_distance)
  gives an indication of the similarity of two images.

  In general, a hamming distance of less than `10` indicates
  that the images are very similar.  A distance of
  less than `20` suggests the images are quite similar. Any
  other distance suggests the images have little in common.

  ### Arguments

  * `image_1` is any `t:Vix.Vips.Image.t/0`.

  * `image_2` is any `t:Vix.Vips.Image.t/0`.

  * `hash_size` is the size in bits of the hash computed
    for each image. See `Image.dhash/2`. The default is `64`.

  Alternatively, both arguments may be image hashes
  returned by `Image.dhash/2`, in which case they must
  be the same size and `hash_size` is ignored.

  ### Returns

  * `{:ok, hamming_distance}` where `hamming_distance` is
    a non-negative integer, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.open!("./test/support/images/Kip_small.jpg")
      iex> Image.hamming_distance(image, image)
      {:ok, 0}

      iex> Image.hamming_distance(<<0b1011::4>>, <<0b0001::4>>)
      {:ok, 2}

  """
  @doc subject: "Operation", since: "0.6.0"

  @spec hamming_distance(
          image_1 :: Vimage.t() | image_hash(),
          image_2 :: Vimage.t() | image_hash(),
          hash_size :: pos_integer()
        ) ::
          {:ok, non_neg_integer()} | {:error, error()}

  def hamming_distance(image_1, image_2, hash_size \\ 64)

  def hamming_distance(%Vimage{} = image_1, %Vimage{} = image_2, hash_size)
      when is_integer(hash_size) and hash_size > 0 do
    with {:ok, hash_1} <- dhash(image_1, hash_size),
         {:ok, hash_2} <- dhash(image_2, hash_size) do
      hamming_distance(hash_1, hash_2)
    end
  end

  def hamming_distance(%Vimage{}, %Vimage{}, hash_size) do
    invalid_argument(:hamming_distance, "hash size", hash_size, "a positive integer")
  end

  def hamming_distance(hash_1, hash_2, _hash_size)
      when is_bitstring(hash_1) and is_bitstring(hash_2) and
             bit_size(hash_1) == bit_size(hash_2) do
    {:ok, count_differing_bits(hash_1, hash_2, 0)}
  end

  def hamming_distance(hash_1, hash_2, _hash_size)
      when is_bitstring(hash_1) and is_bitstring(hash_2) do
    invalid_argument(:hamming_distance, "hashes", {hash_1, hash_2}, "the same size")
  end

  def hamming_distance(image_or_hash_1, image_or_hash_2, _hash_size) do
    invalid_argument(
      :hamming_distance,
      "arguments",
      {image_or_hash_1, image_or_hash_2},
      "two images or two image hashes"
    )
  end

  defp count_differing_bits(<<>>, <<>>, count) do
    count
  end

  defp count_differing_bits(<<bit_1::1, rest_1::bitstring>>, <<bit_2::1, rest_2::bitstring>>, count) do
    count_differing_bits(rest_1, rest_2, count + Bitwise.bxor(bit_1, bit_2))
  end

  # Prebuilt binaries may not have this function because
  # libvips may not have the dependencies required.

  if Code.ensure_loaded?(Vix.Vips.Operation) && function_exported?(Vix.Vips.Operation, :fwfft!, 1) do
    @doc """
    Returns the fast fourier transform (fft) of
    the given image.

    ### Arguments

    * `image` is any `t:Vix.Vips.Image.t/0`.

    ### Returns

    * `{:ok, fft_image}`, or

    * `{:error, reason}`.

    ### Example

        Image.fft(image)

    """
    @doc subject: "Operation"

    @spec fft(Vimage.t()) :: {:ok, Vimage.t()} | {:error, error()}
    def fft(%Vimage{} = image) do
      with {:ok, grey} <- to_colorspace(image, :bw),
           {:ok, transformed} <- Operation.fwfft(grey),
           {:ok, wrapped} <- Operation.wrap(transformed) do
        Operation.abs(wrapped)
      end
    end

    @doc """
    Returns the fast fourier transform (fft) of
    the given image returning an image or
    raising an exception.

    ### Arguments

    * `image` is any `t:Vix.Vips.Image.t/0`.

    ### Returns

    * `fft_image`, or

    * raises an exception.

    ### Example

        iex> "./test/support/images/Hong-Kong-2015-07-1998.jpg"
        iex> |> Image.open!()
        iex> |> Image.fft!()

    """
    @doc subject: "Operation"

    @spec fft!(Vimage.t()) :: Vimage.t() | no_return()
    def fft!(%Vimage{} = image) do
      case fft(image) do
        {:ok, image} -> image
        {:error, reason} -> raise Image.Error, reason
      end
    end

    @doc """
    Attempts to determine the distance
    from the perpendicular for a given image.

    The principle is that rotating the image
    by the skew angle should return an image
    in the upright position.

    The results are very image sensitive and
    perfect results are not guaranteed.

    The algorithm is an implementation of
    [this stackoverflow post](https://stackoverflow.com/questions/52474645/improve-a-picture-to-detect-the-characters-within-an-area/52502597#52502597).

    ### Arguments

    * `image` is any `t:Vix.Vips.Image.t/0`.

    ### Returns

    * `{:ok, skew_angle}` where `skew_angle` is an estimated
      float number of degrees the image is tilted from the
      upright, or

    * `{:error, reason}`.

    """
    @doc subject: "Operation"

    @spec skew_angle(Vimage.t()) :: {:ok, float()} | {:error, error()}

    def skew_angle(%Vimage{} = image) do
      with {:ok, transformed} <- fft(image),
           {:ok, rectangular} <- to_rectangular_coordinates(transformed),
           {:ok, {_columns, rows}} <- Operation.project(rectangular),
           {:ok, blurred} <- Operation.gaussblur(rows, 10.0),
           {:ok, {_v, _x, y, _max_coordinates}} <- Math.top_n(blurred, 1) do
        # The angle in degrees to counter-rotate by.
        {:ok, 270 - 360 * y / height(rows)}
      end
    end

    @doc """
    Attempts to determine the distance from the perpendicular
    for a given image, raising on error.

    See `Image.skew_angle/1`.

    ### Arguments

    * `image` is any `t:Vix.Vips.Image.t/0`.

    ### Returns

    * `skew_angle`, an estimated float number of degrees the
      image is tilted from the upright, or

    * raises an exception.

    """
    @doc subject: "Operation", since: "0.74.0"

    @spec skew_angle!(Vimage.t()) :: float() | no_return()

    def skew_angle!(%Vimage{} = image) do
      case skew_angle(image) do
        {:ok, angle} -> angle
        {:error, reason} -> raise Image.Error, reason
      end
    end
  end

  @doc """
  Convert an image alpha band into a mask.

  Takes an image, extracts its alpha band
  which holds the opacity information and
  inverts the content to produce a mask.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, mask}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(4, 4, color: [10, 20, 30, 128])
      iex> {:ok, mask} = Image.convert_alpha_to_mask(image)
      iex> Image.get_pixel(mask, 0, 0)
      {:ok, [127]}

  """
  @doc subject: "Mask"

  @spec convert_alpha_to_mask(Vimage.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def convert_alpha_to_mask(%Vimage{} = image) do
    if alpha_band = alpha_band(image) do
      with {:ok, mask} <- Operation.extract_band(image, alpha_band) do
        Operation.invert(mask)
      end
    else
      {:error,
       %Image.Error{
         reason: :no_alpha_band,
         operation: :convert_alpha_to_mask,
         message: "Image has no alpha band"
       }}
    end
  end

  @doc """
  Convert an image alpha band into a mask returning
  an image or raising an exception.

  Takes an image, extracts its alpha band
  which holds the opacity information and
  inverts the content to produce a mask.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `mask` image, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(4, 4, color: [10, 20, 30, 128])
      iex> mask = Image.convert_alpha_to_mask!(image)
      iex> Image.shape(mask)
      {4, 4, 1}

  """
  @doc subject: "Mask"

  @spec convert_alpha_to_mask!(Vimage.t()) :: Vimage.t() | no_return()
  def convert_alpha_to_mask!(%Vimage{} = image) do
    case convert_alpha_to_mask(image) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Split the image into a list of its component
  bands.

  This can be considered the inverse of
  `Image.join_bands/1`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * a list of single band images extracted
    from `image`.

  ### Example

      iex> image = Image.new!(3, 3, color: [10, 20, 30])
      iex> bands = Image.split_bands(image)
      iex> length(bands)
      3
      iex> Enum.map(bands, fn band -> hd(Image.get_pixel!(band, 0, 0)) end)
      [10, 20, 30]

  """
  @doc subject: "Split and join", since: "0.13.0"

  @spec split_bands(Vimage.t()) :: [Vimage.t()]
  def split_bands(%Vimage{} = image) do
    for i <- 0..max_band_index(image), do: image[i]
  end

  @doc """
  Joins a list of bands into a single image.

  This can be considered the inverse operation of
  `Image.split_bands/1`.

  ### Arguments

  * `image_list` is any list of `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, image}` where `image` is created by joining
    `image_bands` together, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(3, 3, color: [255, 0, 0])
      iex> bands = Image.split_bands(image)
      iex> {:ok, joined} = Image.join_bands(bands)
      iex> Image.shape(joined)
      {3, 3, 3}
      iex> Image.get_pixel(joined, 1, 1)
      {:ok, [255, 0, 0]}

  """
  @doc subject: "Split and join", since: "0.53.0"

  @spec join_bands(image_list :: [Vimage.t()]) ::
          {:ok, Vimage.t()} | {:error, error()}

  def join_bands([%Vimage{} | _rest] = bands) do
    if Enum.all?(bands, &is_struct(&1, Vimage)) do
      Operation.bandjoin(bands)
    else
      invalid_argument(:join_bands, "bands", bands, "a list of images")
    end
  end

  def join_bands(bands) do
    invalid_argument(:join_bands, "bands", bands, "a non-empty list of images")
  end

  @doc """
  Joins a list of bands into a single image or
  raises an exception.

  This can be considered the inverse operation of
  `Image.split_bands/1`.

  ### Arguments

  * `image_list` is any list of `t:Vix.Vips.Image.t/0`.

  ### Returns

  * an image created by joining `image_bands`
    together, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(3, 3, color: [255, 0, 0])
      iex> bands = Image.split_bands(image)
      iex> joined = Image.join_bands!(bands)
      iex> Image.shape(joined)
      {3, 3, 3}

  """
  @doc subject: "Split and join", since: "0.53.0"

  @spec join_bands!(image_list :: [Vimage.t()]) ::
          Vimage.t() | no_return()

  def join_bands!(bands) do
    case join_bands(bands) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Boolean "and" the bands of an image together to
  produce a single band image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, and_image}` where `and_image` is a single band image that is the
    result of boolean "and"ing the bands of `image` together, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(2, 2, color: [3, 6, 12])
      iex> {:ok, anded} = Image.band_and(image)
      iex> Image.shape(anded)
      {2, 2, 1}
      iex> Image.get_pixel(anded, 0, 0)
      {:ok, [0]}

  """
  @doc subject: "Split and join", since: "0.60.0"

  @spec band_and(image :: Vimage.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def band_and(image) do
    Operation.bandbool(image, :VIPS_OPERATION_BOOLEAN_AND)
  end

  @doc """
  Boolean "and" the bands of an image together to
  produce a single band image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `and_image` where `and_image` is a single band image that is the
    result of boolean "and"ing the bands of `image` together, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(2, 2, color: [3, 6, 12])
      iex> image |> Image.band_and!() |> Image.get_pixel(0, 0)
      {:ok, [0]}

  """
  @doc subject: "Split and join", since: "0.60.0"

  @spec band_and!(image :: Vimage.t()) ::
          Vimage.t() | no_return()

  def band_and!(image) do
    case band_and(image) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Boolean "or" the bands of an image together to
  produce a single band image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, or_image}` where `or_image` is a single band image that is the
    result of boolean "or"ing the bands of `image` together, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(2, 2, color: [3, 6, 12])
      iex> {:ok, ored} = Image.band_or(image)
      iex> Image.shape(ored)
      {2, 2, 1}
      iex> Image.get_pixel(ored, 0, 0)
      {:ok, [15]}

  """
  @doc subject: "Split and join", since: "0.60.0"

  @spec band_or(image :: Vimage.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def band_or(image) do
    Operation.bandbool(image, :VIPS_OPERATION_BOOLEAN_OR)
  end

  @doc """
  Boolean "or" the bands of an image together to
  produce a single band image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `or_image` where `or_image` is a single band image that is the
    result of boolean "or"ing the bands of `image` together, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(2, 2, color: [3, 6, 12])
      iex> image |> Image.band_or!() |> Image.get_pixel(0, 0)
      {:ok, [15]}

  """
  @doc subject: "Split and join", since: "0.60.0"

  @spec band_or!(image :: Vimage.t()) ::
          Vimage.t() | no_return()

  def band_or!(image) do
    case band_or(image) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Boolean "exclusive or" the bands of an image together to
  produce a single band image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `{:ok, xor_image}` where `xor_image` is a single band image that is the
    result of boolean "exclusive or"ing the bands of `image` together, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(2, 2, color: [3, 6, 12])
      iex> {:ok, xored} = Image.band_xor(image)
      iex> {:ok, [xor_value]} = Image.get_pixel(xored, 0, 0)
      iex> xor_value
      9

  """
  @doc subject: "Split and join", since: "0.60.0"

  @spec band_xor(image :: Vimage.t()) ::
          {:ok, Vimage.t()} | {:error, error()}

  def band_xor(image) do
    Operation.bandbool(image, :VIPS_OPERATION_BOOLEAN_EOR)
  end

  @doc """
  Boolean "exclusive or" the bands of an image together to
  produce a single band image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `xor_image` where `xor_image` is a single band image that is the
    result of boolean "exclusive or"ing the bands of `image` together, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(2, 2, color: [3, 6, 12])
      iex> {:ok, [xor_value]} = image |> Image.band_xor!() |> Image.get_pixel(0, 0)
      iex> xor_value
      9

  """
  @doc subject: "Split and join", since: "0.60.0"

  @spec band_xor!(image :: Vimage.t()) ::
          Vimage.t() | no_return()

  def band_xor!(image) do
    case band_xor(image) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Returns a boolean based upon whether a given
  image has an alpha band.

  The determination is a heuristic so certainty
  cannot be guaranteed.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * `true` or `false`.

  ### Examples

      iex> image = Image.open!("./test/support/images/image_with_alpha2.png")
      iex> Image.has_alpha?(image)
      true

      iex> image = Image.open!("./test/support/images/Kamchatka-2019-8754.jpg")
      iex> Image.has_alpha?(image)
      false

  """
  @doc subject: "Image info"

  @spec has_alpha?(Vimage.t()) :: boolean()
  def has_alpha?(%Vimage{} = image) do
    Vimage.has_alpha?(image)
  end

  @doc """
  Returns the band number of the alpha
  channel of an image, or nil if it doesn't
  have one.

  The determination is a heuristic so certainty
  cannot be guaranteed.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Returns

  * An integer in the range `1..4` depending
    on the image interpretation. Returns `nil`
    if there is no alpha band. The integer
    is a 0-based offset and can therefore be
    directly used to access the band. For example
    `image[alpha_band(image)]`.

  ### Examples

      iex> image = Image.new!(5, 5, color: [10, 20, 30, 255])
      iex> Image.alpha_band(image)
      3

      iex> image = Image.new!(5, 5, color: [10, 20, 30])
      iex> Image.alpha_band(image)
      nil

  """
  @doc subject: "Split and join"

  @spec alpha_band(Vimage.t()) :: 1..4 | nil
  def alpha_band(%Vimage{} = image) do
    if has_alpha?(image) do
      Vimage.bands(image) - 1
    else
      nil
    end
  end

  @doc """
  Casts an image from one band format to another.

  The band format is the numeric type of each pixel.
  In the common case of `sRGB` images, the format is
  `{:u, 8}` meaning unsigned 8-bit values.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `band_format` is any known band format. See
    `Image.BandFormat.known_band_formats/0`.

  ### Returns

  * `{:ok, cast_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(2, 2, color: [50, 100, 150])
      iex> {:ok, cast_image} = Image.cast(image, {:u, 16})
      iex> Image.band_format(cast_image)
      {:u, 16}

  """
  @doc since: "0.30.0", subject: "Operation"

  @spec cast(Vimage.t(), BandFormat.t()) :: {:ok, Vimage.t()} | {:error, error()}
  def cast(%Vimage{} = image, band_format) do
    with {:ok, band_format} <- Image.Error.put_operation(BandFormat.validate(band_format), :cast) do
      Operation.cast(image, band_format)
    end
  end

  @doc """
  Casts an image from one band format to another or
  raises an exception.

  The band format is the numeric type of each pixel.
  In the common case of `sRGB` images, the format is
  `{:u, 8}` meaning unsigned 8-bit values.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `band_format` is any known band format. See
    `Image.BandFormat.known_band_formats/0`.

  ### Returns

  * `cast_image`, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(2, 2, color: [50, 100, 150])
      iex> image |> Image.cast!({:f, 32}) |> Image.band_format()
      {:f, 32}

  """
  @doc since: "0.42.0", subject: "Operation"

  @spec cast!(Vimage.t(), BandFormat.t()) :: Vimage.t() | no_return()
  def cast!(%Vimage{} = image, band_format) do
    case cast(image, band_format) do
      {:ok, casted} -> casted
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Execute a function over the image without
  its alpha band (if any) ensuring the alpha
  band is replaced when the function returns.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `fun` is any 1-arity function that is
    required to return `{:ok, image}` or
    `{:error, reason}`.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(5, 5, color: [10, 20, 30, 255], bands: 4)
      iex> {:ok, result} = Image.without_alpha_band(image, fn without_alpha ->
      ...>   {:ok, without_alpha}
      ...> end)
      iex> Image.bands(result)
      4

  """
  @doc since: "0.29.0", subject: "Operation"

  @spec without_alpha_band(
          Vimage.t(),
          (Vimage.t() -> {:ok, Vimage.t()} | {:error, error()})
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def without_alpha_band(%Vimage{} = image, fun) when is_function(fun, 1) do
    {without_alpha, alpha} = split_alpha(image)

    case fun.(without_alpha) do
      {:ok, image} -> bandjoin(image, alpha)
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Execute a function over the image casting it
  first to a color space and ensuring the color
  space conversion is reverted when the function
  returns.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `colorspace` is any valid color space.
    See `Image.Interpretation.known_interpretations/0`.

  * `fun` is any 1-arity function that is
    required to return `{:ok, image}` or
    `{:error, reason}`.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :red)
      iex> {:ok, adjusted} = Image.with_colorspace(image, :lch, fn converted ->
      ...>   Image.Math.multiply(converted, [1.0, 0.5, 1.0])
      ...> end)
      iex> Image.colorspace(adjusted)
      :srgb

  """
  @doc since: "0.29.0", subject: "Operation"

  @spec with_colorspace(
          Vimage.t(),
          colorspace :: Interpretation.t(),
          (Vimage.t() -> {:ok, Vimage.t()} | {:error, error()})
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def with_colorspace(image, colorspace, fun) do
    original_colorspace = colorspace(image)

    # A round trip back to the original colorspace keeps the gain map valid.
    with {:ok, converted} <- convert_colorspace(image, colorspace) do
      case fun.(converted) do
        {:ok, image} -> convert_colorspace(image, original_colorspace)
        other -> other
      end
    end
  end

  @doc """
  Execute a function over the image casting it
  first to a different band format and ensuring the band
  format reverted when the function returns.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `band_format` is any valid band format.
    See `Image.BandFormat.known_band_formats/0`.

  * `fun` is any 1-arity function that is
    required to return `{:ok, image}` or
    `{:error, reason}`.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.open!("./test/support/images/Singapore-2016-09-5887.jpg")
      iex> {:ok, updated_image} = Image.with_band_format(image, {:s, 16}, fn i -> {:ok, i} end)
      iex> Image.band_format(updated_image)
      {:u, 8}

  """
  @doc since: "0.35.0", subject: "Operation"

  @spec with_band_format(
          Vimage.t(),
          band_format :: BandFormat.t(),
          (Vimage.t() -> {:ok, Vimage.t()} | {:error, error()})
        ) ::
          {:ok, Vimage.t()} | {:error, error()}

  def with_band_format(image, band_format, fun) do
    original_band_format = band_format(image)
    converted = cast(image, band_format)

    with {:ok, converted} <- Image.Error.put_operation(converted, :with_band_format) do
      case fun.(converted) do
        {:ok, image} -> cast_back(image, original_band_format)
        other -> other
      end
    end
  end

  defp cast_back(image, original_band_format) do
    image
    |> cast(original_band_format)
    |> Image.Error.put_operation(:with_band_format)
  end

  @doc """
  For each page of an image, execute `fun/1` then
  reassemble the pages.

  If the function is successful for each page,
  assemble the new pages (returned from `fun/1`)
  into a new image.

  `crop/5`, `resize/3` and `thumbnail/3` work page by page
  already. Use this function for others that move or resize the
  content, such as `rotate/3` and `flip/2`, which treat a
  multi-page image as one tall image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` in `.gif`
     or `.png` multi-page format.

  * `fun` is any 1-arity function that takes a
    page as a `t:Vix.Vips.Image.t/0` as its argument
    and is required to return either `{:ok, new_page_image}`
    or `{:error, reason}` as its return value.

  ### Returns

  * `{:ok, mapped_joined_image}` where all the new pages returned
    from `fun/1` are assembled into `mapped_image`, or

  * `{:error, reason}`.

  ### Examples

      # The option `pages: -1` means load all the pages of a multi-page image.
      iex> image = Image.open!("./test/support/images/animated.webp", pages: :all)
      iex> {:ok, _mapped_image} = Image.map_join_pages(image, &Image.equalize/1)

      # Also works for .gif images
      iex> image = Image.open!("./test/support/images/animated.gif", pages: :all)
      iex> {:ok, _mapped_image} = Image.map_join_pages(image, &Image.equalize/1)

      # If an image isn't opened with `pages: :all` then only
      # the first page of an image is loaded.
      iex> image_2 = Image.open!("./test/support/images/animated.webp")
      iex> {:error, %Image.Error{reason: :missing_page_height}} = Image.map_join_pages(image_2, &Image.equalize/1)
      iex> :ok
      :ok

  """
  @doc since: "0.39.0", subject: "Operation"

  @spec map_join_pages(Vimage.t(), (Vimage.t() -> {:ok, Vimage.t()} | {:error, error()})) ::
          {:ok, Vimage.t()} | {:error, error()}

  def map_join_pages(%Vimage{} = image, fun) when is_function(fun, 1) do
    if pages(image) == 1 do
      fun.(image)
    else
      do_map_join_pages(image, fun)
    end
  end

  # Splits the image into its pages, applies the function to each and joins
  # them again. The headers of the new image then have to say how it divides.
  defp do_map_join_pages(image, fun) do
    with {:ok, {count, _page_height} = layout} <- page_layout(image, :map_join_pages),
         {:ok, new_pages} <- page_failure(map_pages(image, layout, fun), :map_join_pages),
         {:ok, new_image} <- join(new_pages, across: 1) do
      set_page_headers(new_image, count, div(height(new_image), count))
    end
  end

  defp set_page_headers(image, count, page_height) do
    case mutate(image, &set_page_fields(&1, count, page_height)) do
      {:ok, updated_image} ->
        {:ok, updated_image}

      {:error, reason} ->
        {:error,
         %Image.Error{
           reason: :page_height_not_set,
           operation: :map_join_pages,
           value: reason,
           message: "Could not set the page-height header. Reason: #{inspect(reason)}"
         }}
    end
  end

  defp set_page_fields(mutable_image, count, page_height) do
    with :ok <- VipsMutableImage.set(mutable_image, "n-pages", :gint, count) do
      VipsMutableImage.set(mutable_image, "page-height", :gint, page_height)
    end
  end

  # Sets the page headers without decoding the image, as `mutate/2` would: the
  # pages of a large PDF may not fit in memory. libvips takes each header from
  # the first image of an operation that has it, so the image is inserted over
  # a single pixel that carries them.
  defp put_page_headers(image, count, page_height) do
    with {:ok, pixel} <- page_headers_pixel(image, count, page_height) do
      Operation.insert(pixel, image, 0, 0, expand: true)
    end
  end

  defp page_headers_pixel(image, count, page_height) do
    header = [
      interpretation: Vimage.interpretation(image),
      xres: Vimage.xres(image),
      yres: Vimage.yres(image)
    ]

    with {:ok, pixel} <- Operation.black(1, 1, bands: bands(image)),
         {:ok, pixel} <- Operation.cast(pixel, Vimage.format(image)),
         {:ok, pixel} <- Operation.copy(pixel, header) do
      mutate(pixel, &set_page_fields(&1, count, page_height))
    end
  end

  # How many pages an image holds and the height of each. The "n-pages"
  # header does not say: it counts the pages of the file, however many of
  # them were opened. As in libvips, a page height that does not divide the
  # image means that it is one page.
  defp page_layout(image, operation) do
    height = height(image)

    with {:ok, page_height} <- page_height(image, operation) do
      if page_height < height and rem(height, page_height) == 0 do
        {:ok, {div(height, page_height), page_height}}
      else
        {:ok, {1, height}}
      end
    end
  end

  defp page_height(image, operation) do
    case VipsImage.header_value(image, "page-height") do
      {:ok, page_height} when is_integer(page_height) and page_height > 0 ->
        {:ok, page_height}

      _missing ->
        message =
          "Image does not have a page-height header. " <>
            "Perhaps the image wasn't opened with the `pages: :all` option or " <>
            "libvips wasn't built with libwebp-dev/libgif-dev configured? " <>
            "Run `vips --vips-config` from the command line to check."

        {:error, %Image.Error{reason: :missing_page_height, operation: operation, message: message}}
    end
  end

  # Applies `fun` to each page as an image of its own. The page headers of the
  # whole image are overridden, since they would split a page that grows: a
  # page height of 0 is none.
  defp map_pages(image, {count, page_height}, fun) do
    with {:ok, pixel} <- page_headers_pixel(image, 1, 0) do
      1..count
      |> Enum.reduce_while({:ok, []}, &map_page(&1, &2, image, page_height, pixel, fun))
      |> reverse_pages()
    end
  end

  defp map_page(n, {:ok, pages}, image, page_height, pixel, fun) do
    top = page_height * (n - 1)

    result =
      with {:ok, page} <- Operation.extract_area(image, 0, top, width(image), page_height),
           {:ok, page} <- Operation.insert(pixel, page, 0, 0, expand: true) do
        fun.(page)
      end

    case result do
      {:ok, new_page} -> {:cont, {:ok, [new_page | pages]}}
      {:error, reason} -> {:halt, {:error, {:page, n, reason}}}
    end
  end

  defp reverse_pages({:ok, pages}) do
    {:ok, Enum.reverse(pages)}
  end

  defp reverse_pages(error) do
    error
  end

  defp page_failure({:error, {:page, n, reason}}, operation) do
    {:error,
     %Image.Error{
       reason: :page_failed,
       operation: operation,
       value: {n, reason},
       message: "Page #{n} returned #{inspect(reason)}"
     }}
  end

  defp page_failure(result, _operation) do
    result
  end

  @doc """
  Extract each page of a multi-page image into its
  own image.

  Each is an ordinary image, for which `pages/1` is `1`, and is
  not decoded until it is used. When only some pages were opened,
  those are the ones returned.

  Not all image types support multi-page images.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` in `.gif`
     or `.png` multi-page format.

  ### Returns

  * `{:ok, list_of_images}`, or

  * `{:error, reason}`.

  ### Notes

  The `pages: :all` option should be used when opening the
  multi-page image.

  ### Example

      iex> image = Image.open!("./test/support/images/animated.gif", pages: :all)
      iex> {:ok, list_of_images} = Image.extract_pages(image)
      iex> Enum.count(list_of_images)
      19

  """
  @doc since: "0.44.0", subject: "Operation"

  @spec extract_pages(Vimage.t()) :: {:ok, [Vimage.t()]} | {:error, error()}

  def extract_pages(%Vimage{} = image) do
    with {:ok, layout} <- page_layout(image, :extract_pages) do
      image
      |> map_pages(layout, &{:ok, &1})
      |> page_failure(:extract_pages)
    end
  end

  @doc """
  Outputs an inline preview of an image to
  an iTerm2 terminal.

  Only iTerm2 terminal windows are supported.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or
    a tuple of the form `{:ok, image}`.

  ### Returns

  * The `image` parameter as provided, unchanged, with the
    side effect of emitting an image preview on
    an iTerm terminal, or

  * `{:error, reason}` if the terminal is not iTerm2 or the
    preview cannot be rendered.

  ### Notes

  * The function `Image.p/1` is delegated to
    this function.

  * The maximum width of the preview can be set
    by the environment variable `#{@max_width_env_key}`.
    The default is `1_000` pixels wide. If the width
    of the image is greater than the maximum it will be
    resized to the maximum width for the preview.

  * Intended to be used as shortcut in `iex`.
    It can be included in an `.iex.exs` file:

      # .iex.exs
      import_if_available(Image, only: [preview: 1])

  ### Example

  This example is illustrative only since the output
  depends on running in an iTerm2 terminal window.

      # In an iex session running in an iTerm2 terminal window
      image = Image.open!("./test/support/images/Kip_small.jpg")
      Image.preview(image)
      #=> An inline image preview is emitted to the terminal

  """
  @doc subject: "Display", since: "0.13.0"

  @spec preview(Vimage.t() | {:ok, Vimage.t()}) ::
          Vimage.t() | {:ok, Vimage.t()} | {:error, error()}

  def preview(%Vimage{} = image) do
    with {:ok, "iTerm2"} <- supported_terminal(System.get_env("LC_TERMINAL")),
         {:ok, resized} <- maybe_resize_to_fit(image, shape(image)),
         {:ok, binary} <- VipsImage.write_to_buffer(resized, ".png") do
      {prelude, epilog} = get_prelude_epilog_for_term(System.get_env("TERM"))
      encoded_image = Base.encode64(binary, padding: true)
      bin_size = byte_size(binary)
      head = prelude <> "]1337;File=size=#{bin_size};inline=1:"
      IO.write(head <> encoded_image <> epilog)
      image
    end
  end

  def preview({:ok, %Vimage{} = image}) do
    case preview(image) do
      %Vimage{} = image -> {:ok, image}
      {:error, _reason} = error -> error
    end
  end

  @doc """
  Outputs an inline preview of an image to
  an iTerm2 terminal.

  Only iTerm2 terminal windows are supported.

  Delegates to `Image.preview/1`

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  ### Notes

  * The function `Image.p/1` is delegated to
    this function.

  * The maximum width of the preview can be set
    by the environment variable `#{@max_width_env_key}`.
    The default is `1_000` pixels wide. If the width
    of the image is greater than the maximum it will be
    resized to the maximum width for the preview.

  * Intended to be used as shortcut in `iex`.
    It can be included in `.iex.exs` file:

      # .iex.exs
      import_if_available(Image, only: [p: 1])

  ### Returns

  * `image`, so that the call can sit in a pipeline, or

  * `{:error, reason}`.

  ### Example

  This example is illustrative only since the output
  depends on running in an iTerm2 terminal window.

      # In an iex session running in an iTerm2 terminal window
      image = Image.open!("./test/support/images/Kip_small.jpg")
      Image.p(image)
      #=> An inline image preview is emitted to the terminal

  """
  @doc subject: "Display", since: "0.13.0"

  @spec p(Vimage.t()) :: Vimage.t() | {:error, error()}
  def p(image) do
    preview(image)
  end

  defp supported_terminal("iTerm2" = terminal) do
    {:ok, terminal}
  end

  defp supported_terminal(terminal) do
    message =
      "Unsupported terminal #{inspect(terminal)}. iTerm2 is required for inline image display."

    {:error,
     %Image.Error{
       reason: :unsupported_terminal,
       operation: :preview,
       value: terminal,
       message: message
     }}
  end

  defp get_prelude_epilog_for_term("screen" <> _rest) do
    {@esc <> "Ptmux;" <> @esc <> @esc, @ctrl_g <> @ctrl_g <> "\\\r\n"}
  end

  defp get_prelude_epilog_for_term(_term) do
    {@esc, @esc <> "\\" <> "\r\n"}
  end

  defp maybe_resize_to_fit(image, {width, _height, _bands}) do
    max_width =
      @max_width_env_key
      |> System.get_env(@default_max_width)
      |> String.to_integer()

    if width > max_width do
      thumbnail(image, max_width)
    else
      {:ok, image}
    end
  end

  @doc """
  Returns the number of operating system
  threads available for use by `libvips`.

  By default the number of threads will be
  the number of cores in the system.

  Since image processing is CPU intensive it
  may be appropriate to reduce the number of
  threads to be available to reduce the risk
  of CPU starvation for other workloads.

  See `Image.put_concurrency/1`.

  ### Returns

  * the number of threads as a positive integer.

  ### Example

      iex> Image.get_concurrency() > 0
      true

  """
  @doc subject: "Configuration"

  @spec get_concurrency :: pos_integer()
  def get_concurrency do
    Vix.Vips.concurrency_get()
  end

  @doc """
  Sets the number of available threads for use
  by `libvips`.

  By default this is the same as the number of
  cores in the system. Reducing this number may
  prevent CPU starvation for other workloads.

  ### Arguments

  * `concurrency` is a positive integer denoting
    the maximum number of threads that `libvips` will
    use for concurrency.

  ### Returns

  * the updated concurrency as a positive integer.

  ### Example

  This example is illustrative only since executing
  it would change the concurrency for all other
  image processing.

      # Limit libvips to a maximum of two threads
      Image.put_concurrency(2)
      #=> 2

  """
  @doc subject: "Configuration"

  @spec put_concurrency(pos_integer()) :: pos_integer()
  def put_concurrency(concurrency) when is_integer(concurrency) and concurrency > 0 do
    # `concurrency_set/1` always returns `:ok`.
    Vix.Vips.concurrency_set(concurrency)
    get_concurrency()
  end

  @doc """
  Returns the aspect of an image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a keyword list of options.

  ### Options

  * `:square_ratio` indicates when an image
    is to be considered square. It is a floating
    point indicator of the ratio between the width
    and height below which the image is considered
    square. The default is `0.0` meaning that the
    dimensions must be exactly equal in order for
    the image to be considered square.

  ### Returns

  * Either `:landscape`, `:portrait` or `:square`.

  ### Example

      iex> puppy = Image.open!(Path.expand("test/support/images/puppy.webp"))
      iex> Image.aspect(puppy, square_ratio: 0.05)
      :landscape

  """
  @doc subject: "Image info"

  @spec aspect(Vimage.t(), options :: Keyword.t()) :: aspect()
  def aspect(%Vimage{} = image, options \\ []) do
    square_ratio = Keyword.get(options, :square_ratio, @square_when_ratio_less_than)
    width = Image.width(image)
    height = Image.height(image)
    ratio = abs(1.0 - width / height)

    cond do
      ratio <= square_ratio -> :square
      width > height -> :landscape
      height > width -> :portrait
    end
  end

  @doc """
  Returns the version of `libvips` in
  operation.

  ### Returns

  * `{:ok, version}` where `version` is a `t:Version.t/0`, or

  * `:error` if the version string reported by `libvips`
    cannot be parsed.

  ### Example

      iex> match?({:ok, %Version{}}, Image.vips_version())
      true

  """
  @doc subject: "Configuration"

  @spec vips_version :: {:ok, Version.t()} | :error
  def vips_version do
    Vix.Vips.version()
    |> Version.parse()
  end

  @doc """
  Returns whether the `libvips` in use can decode an image format.

  The answer comes from decoding a pixel of a tiny sample image
  shipped with this library, not from the list of loaders: libheif
  reads the header of a HEIC file even when it has no HEVC decoder,
  so a HEIC image opens and then fails when its pixels are read.
  The libvips that Vix ships precompiled decodes AVIF but not HEIC,
  JPEG XL or JPEG 2000. A libvips built with libheif and libde265,
  used with `VIX_COMPILATION_MODE=PLATFORM_PROVIDED_LIBVIPS`,
  decodes HEIC.

  Nothing is cached: each call decodes the sample again, which
  takes well under a millisecond.

  ### Arguments

  * `format` is one of the formats returned by
    `Image.capability_formats/0`.

  ### Returns

  * `true` if a pixel of the sample decodes, or

  * `false` if it does not, or if `format` is not one of
    `Image.capability_formats/0`.

  ### Examples

      iex> Image.decodes?(:png)
      true

      iex> Image.decodes?(:bmp)
      false

  """
  @doc subject: "Configuration"
  @doc since: "1.2.0"

  @spec decodes?(format :: atom()) :: boolean()
  def decodes?(format) do
    Image.Capability.decodes?(format)
  end

  @doc """
  Returns whether the `libvips` in use can encode an image format.

  The answer comes from encoding a tiny image with the format's
  default options. HEIC is encoded with HEVC, so the libvips that Vix
  ships precompiled encodes AVIF but not HEIC. libvips has no SVG
  saver, so `:svg` is never encoded.

  Nothing is cached: each call encodes the image again.

  ### Arguments

  * `format` is one of the formats returned by
    `Image.capability_formats/0`.

  ### Returns

  * `true` if the image encodes, or

  * `false` if it does not, or if `format` is not one of
    `Image.capability_formats/0`.

  ### Examples

      iex> Image.encodes?(:webp)
      true

      iex> Image.encodes?(:svg)
      false

  """
  @doc subject: "Configuration"
  @doc since: "1.2.0"

  @spec encodes?(format :: atom()) :: boolean()
  def encodes?(format) do
    Image.Capability.encodes?(format)
  end

  @doc """
  Returns the image formats that `Image.decodes?/1` and
  `Image.encodes?/1` can check.

  ### Returns

  * A sorted list of format atoms.

  ### Example

      iex> Image.capability_formats()
      [:avif, :gif, :heic, :jp2, :jpeg, :jxl, :png, :svg, :tiff, :webp]

  """
  @doc subject: "Configuration"
  @doc since: "1.2.0"

  @spec capability_formats :: [atom()]
  def capability_formats do
    Image.Capability.formats()
  end

  ### Helpers

  # defp build_option_string(options, other_options) do
  #   "[" <> options <> "," <> join_options(other_options) <> "]"
  # end
  #
  # defp build_option_string(options) do
  #   "[" <> join_options(options) <> "]"
  # end
  #
  # defp join_options(options) do
  #   Enum.map_join(options, ",", fn {k, v} -> "#{k}=#{v}" end)
  # end

  defp file_exists?(path, operation) do
    if File.exists?(path, [:raw]) do
      {:ok, path}
    else
      {:error, Image.Error.wrap(:enoent, path: path, operation: operation)}
    end
  end

  defp xy_offset(%Vimage{} = _image, _overlay, x, y)
       when is_number(x) and is_number(y) and x >= 0 and y >= 0 do
    {x, y}
  end

  # Offset from the right of the image
  defp xy_offset(%Vimage{} = base_image, overlay, x, y) when is_number(x) and x < 0 do
    x = Image.width(base_image) - Image.width(overlay) + x
    xy_offset(base_image, overlay, x, y)
  end

  # Offset from the bottom of the image
  defp xy_offset(%Vimage{} = base_image, overlay, x, y) when is_number(y) and y < 0 do
    y = Image.height(base_image) - Image.height(overlay) + y
    xy_offset(base_image, overlay, x, y)
  end

  defp xy_offset(%Vimage{} = base_image, %Vimage{} = overlay, x, y)
       when is_number(x) and is_atom(y) do
    y = offset_from(y, Image.height(base_image), Image.height(overlay))
    {x, y}
  end

  defp xy_offset(%Vimage{} = base_image, %Vimage{} = overlay, x, y)
       when is_atom(x) and is_number(y) do
    x = offset_from(x, Image.width(base_image), Image.width(overlay))
    {x, y}
  end

  defp xy_offset(%Vimage{} = base_image, %Vimage{} = overlay, x, y) do
    x = offset_from(x, Image.width(base_image), Image.width(overlay))
    y = offset_from(y, Image.height(base_image), Image.height(overlay))
    {x, y}
  end

  # Used for x offset
  defp offset_from(:left, _base_size, _overlay_size) do
    0
  end

  defp offset_from(:right, base_size, overlay_size) do
    base_size - overlay_size
  end

  defp offset_from(:center, base_size, overlay_size) do
    div(base_size, 2) - div(overlay_size, 2)
  end

  # Used for y offset
  defp offset_from(:top, _base_size, _overlay_size) do
    0
  end

  defp offset_from(:bottom, base_size, overlay_size) do
    base_size - overlay_size
  end

  defp offset_from(:middle, base_size, overlay_size) do
    div(base_size, 2) - div(overlay_size, 2)
  end

  defp validate_offset(_axis, offset)
       when is_number(offset) or offset in [:left, :right, :center, :top, :bottom, :middle] do
    {:ok, offset}
  end

  defp validate_offset(axis, offset) do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :compose,
       value: {axis, offset},
       message:
         "Invalid offset position #{inspect(offset)}. " <>
           "Valid positions are a number, :left, :right, :center, :top, :bottom and :middle"
     }}
  end

  @doc false
  def validate_transferable_image(image) do
    case shape(image) do
      {width, height, bands} when bands == 3 ->
        {width, height, bands}

      other ->
        {:error,
         %Image.Error{
           reason: :wrong_band_count,
           operation: :to_evision,
           value: other,
           message:
             "Only images with three bands can be transferred to eVision. " <>
               "Found an image of shape #{inspect(other)}"
         }}
    end
  end

  @doc false
  def evision_configured? do
    match?({:module, _module}, Code.ensure_compiled(Evision))
  end

  @doc false
  def xav_configured? do
    match?({:module, _module}, Code.ensure_compiled(Xav.Reader))
  end

  # Builds the error returned by the fall-through clause of a function
  # whose other clauses are guarded. Keeping it in one place means every
  # such function reports an invalid argument the same way: a reason the
  # caller can match on, the offending value, and a message naming what
  # was expected.
  defp invalid_size(operation, width, height) do
    {:error,
     %Image.Error{
       reason: :invalid_argument,
       operation: operation,
       value: {width, height},
       message: "Invalid width and height #{inspect({width, height})}. Must be positive integers"
     }}
  end

  defp invalid_argument(operation, name, value, expected) do
    {:error,
     %Image.Error{
       reason: :invalid_argument,
       operation: operation,
       value: value,
       message: "Invalid #{name} #{inspect(value)}. Must be #{expected}"
     }}
  end
end
