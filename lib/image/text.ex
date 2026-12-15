defmodule Image.Text do
  @moduledoc """
  Functions for the creation of images from text.

  ### Fonts

  Text is drawn by Pango, which finds a font by its family name, the
  `:font` option. There are two ways to draw with fonts that are not
  installed on the system:

  * **`:font_file`** loads one font file for a call. Give the font's
    family name in `:font` too.

  * **A fontconfig configuration** names the folders fonts are found
    in, so every font in them can be used by family name with no
    `:font_file`. Write a `fonts.conf` and point the `FONTCONFIG_FILE`
    environment variable at it. A `<dir prefix="relative">` element
    is read relative to the `fonts.conf`, so the file can sit beside
    the fonts in the application's `priv` folder. List the system
    folders after your own so that scripts your fonts do not cover
    still have a font:

  ```xml
  <?xml version="1.0"?>
  <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
  <fontconfig>
    <dir prefix="relative">.</dir>
    <dir>/usr/share/fonts</dir>
    <dir>/usr/local/share/fonts</dir>
    <dir>/System/Library/Fonts</dir>
    <dir>/Library/Fonts</dir>
    <cachedir prefix="xdg">my_app-fontconfig</cachedir>
  </fontconfig>
  ```

  `:font` may name several families separated by commas, such as
  `"Inter, Vazirmatn"`. Pango draws each character in the first
  family that has a glyph for it, so a Latin font can be paired with
  one for Arabic or another script, each found through fontconfig.
  The line heights `:max_lines` and `:height` are fitted to are
  measured with the text's own characters, so a script that stands
  taller is measured as it is drawn.

  On Linux, Pango uses fontconfig, so both work as they are. On
  macOS, Pango uses the system's CoreText backend by default, which
  never sees a font loaded through fontconfig: `:font_file` and
  `FONTCONFIG_FILE` are both silently ignored and a system font is
  drawn instead. Set `PANGOCAIRO_BACKEND=fc` as well, and both work
  on macOS as they do on Linux.

  Both environment variables are read when libvips starts, so set
  them before the BEAM starts: in the shell, in a release's
  `rel/env.sh.eex`, or in the service definition. Setting them with
  `System.put_env/2` at runtime has no effect. `Image.meme/3`'s
  bundled Anton font is loaded as a `:font_file` and needs the same
  setting on macOS.

  """

  alias Vix.Vips.Image, as: Vimage

  alias Image.Vips.Image, as: VipsImage
  alias Image.Vips.Operation
  alias Image.Options
  require Image.Options.Text

  @span_params [:letter_spacing, :font_weight]

  # How many graphemes of a text are laid out first when it is fitted.
  @leading_graphemes 64

  # How many different graphemes of a text the height of its lines is
  # measured with.
  @sample_graphemes 1_024

  # How many lines are measured to tell whether `:max_lines` of them can be
  # drawn, and a height in pixels that libvips is well short of drawing.
  @sample_lines 32
  @undrawable_height 100_000

  # The characters Pango ends a line at.
  @line_ends ["\n", "\r", "\u2028", "\u2029"]

  # A comment, tag, entity or grapheme of Pango markup. A `<` or `&` that
  # starts none of these makes the markup invalid, so it takes the rest of
  # the markup with it: looking for the end of every one that follows takes
  # time that grows with the square of the markup's length.
  @markup_token ~r/<!--.*?-->|<(?:"[^"]*+"|'[^']*+'|[^'">])*+>|&[^;\s]*+;|[<&].*+|\X/su

  @typedoc """
  How `text_with_fit/2` set the text: the font size it chose, the
  text it shows and whether that text was cut short.
  """
  @type fit :: %{
          font_size: non_neg_integer(),
          text: String.t(),
          truncated?: boolean()
        }

  @doc """
  Create a new image from the provided string and
  formatting options.

  `text/2` creates an image with the
  following steps:

  * Render the text.

  * Add an optional background color.

  * Expand the background according to the required padding.

  The text can be rendered as a positive (the default)
  in which an image of the provided string is rendered
  in the provided font, weight, size, fill color and
  stroke color.

  It can also be rendered transparently in which case
  a background color is required against which the
  transparent text can be composed. If not provided,
  the background color will be black.

  After rendering the text and composing it against
  the (optional) background, the background can
  be expanded to provide some padding between the
  text and any base image onto which it is later
  composed.  The default no padding.

  ### The Pango markup language

  The text string can take advantage of
  [Pango markup language](https://docs.gtk.org/Pango/pango_markup.html) that
  provides some simple HTML-like text transformation
  capabilities. Note that some of the options to `Image.Text.text/2`,
  such as `:font_weight` and `:letter_spacing` operate by adding markup
  to the provided string.

  ### Arguments

  * `string` is any string. The string will be
    HTML-escaped to avoid malicious code injection. If you
    are completely confident that the text is safe then
    you can pass it by calling with `Phoenix.HTML.raw/1`
    on the string first.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  See also the options for `Image.Text.simple_text/2` which
  is ultimately called by this function.

  * `:font` is any font recognised on the host system, or a
    comma-separated list of families (see "Fonts" in the module
    documentation).
    The default is "Helvetica". The system command `fc-list`
    can typically be used to see what fonts are available.

  * `:font_size` is an integer font size in pixels, or a list
    of them. The default is `50`. Given a list, the text is set at
    the largest size at which it fits in `:max_lines` lines and
    within `:height`, and at the smallest size, shortened, when it
    fits at none. A list requires `:width`.

  * `:max_lines` is the most lines the text may take when it is
    wrapped at `:width`. Text that does not fit at the smallest
    `:font_size` is cut at the end of a word (or a sentence, see
    `:shorten_at`), or between graphemes in text written without
    spaces, and `:ellipsis` is added. `text_with_fit/2` reports the
    size chosen and the text kept.
    Markup passed with `Phoenix.HTML.raw/1` is cut to the lines
    but not shortened. Words are kept whole when fitting: a word
    wider than `:width` steps the text down a size or is cut.
    Requires `:width`. The default is `nil`, meaning no limit.

  * `:ellipsis` is the string added to shortened text. The
    default is `"…"`.

  * `:shorten_at` is where text that fits at no size is cut:
    `:word` (the default) or `:sentence`. With `:sentence` the text
    keeps as many whole sentences as fit, and is cut at a word when
    not even the first one does. A sentence ends at `.`, `!`, `?`,
    `…`, `؟` or `۔` followed by a space or the end of the text, or
    at `。`, `！` or `？`. The `:ellipsis` is added either way; pass
    `ellipsis: ""` to end at the sentence's own punctuation.

  * `:font_weight` is one of `:thin`, `:ultralight`, `:light`,
    `:semilight`, `:book`, `:normal`, `:medium`, `:semibold`, `:bold`,
    `:ultrabold`, `:heavy` or `:ultraheavy`, or another name Pango has
    for one of those, such as `:regular`, `:extrabold` or `:black`. A
    name can also be a string, such as `"bold"` or `"Semi-Bold"`. It can
    also be an integer between `1` and `1_000`. The default is
    `:normal` which is equivalent to `400`.

  * `:font_file` is a path to any `.ttf` font file. If specified,
    the `:font` parameter is also required. On macOS it takes effect
    only when `PANGOCAIRO_BACKEND=fc` is set; see "Fonts" in the
    module documentation, which also covers `FONTCONFIG_FILE`.

  * `:dpi` sets the resolution of the text generation, a positive
    integer. The
    default `72` which is suitable for screen output. `300`
    may be more appropriate for printed output.

  * `:text_fill_color` is the fill color of the text.
    The default is "white". If set to `:transparent` then
    the text will be rendered transparently against
    a background. A black background will be forced if a
    `:background_fill_color` is not provided. If set to
    `:markup` then the color of each part of the text is
    taken from the Pango markup, allowing text of more than
    one color. Text with no color set in the markup is
    rendered black.

  * `:background_fill_opacity` is the opacity of the background fill, as
    any `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an integer in
    `0..255` as the same value in 8-bit notation, or `:transparent` /
    `:opaque`. The default is `0.7`.

  * `:padding` is the padding in pixels between the
    text and the edge of the background.  It can be expressed
    as a single integer integer in which case the same padding
    is applied to all four sides of the image.  It can also
    be expressed as a list of two integers like `[0, 0]`.
    The first integer will be used as the padding for the
    left and right of the image. The second integer will be used
    for the top and bottom of the image.  Another alternative is
    to pass a `t:Vix.Vips.Image.t/0` in which case the padding will be derived
    from the image dimensions such that the background covers the
    whole of the image.  The default is `[0, 0]`.

  * `:align` indicates how multiple lines of text are aligned.
    The options are `:left`, `:right` and `:center`. The default
    is `:left`.

  * `:letter_spacing` is the amount of space in pixels between each letter.
    Default is `:normal`.

  * `:background_fill_color` is the background fill color behind
    the text. The default is `:none` which indicates no
    background.

  * `:background_stroke_color` is the colour of the outline
    of the background. The default is "none".

  * `:background_stroke_width` is the integer size in pixels
    of the background border. The default is `1`.

  * `:background_stroke_opacity` is the opacity of the background
    string, as any `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an
    integer in `0..255` as the same value in 8-bit notation, or
    `:transparent` / `:opaque`. The default is `0.7`.

  * `:width` is the maximum width of the generated text image, a
    positive integer number of pixels.
    Text is wrapped at words to fit, and a word wider than `:width`
    is broken between characters. The default is calculated by the
    rendering engine based upon the font and other options.

  * `:height` is the maximum height of the generated text image, a
    positive integer number of pixels. The
    default is calculated by the rendering engine based upon the font
    and other options. `:height` may only be specified if `:width` is
    also specified.

  * `:x` is the horizontal location of the text on its background.
    The value is either a non-negative integer or one of `:left`,
    `:right` or `:center`. The default is `:center` if `:width` is
    specified and `:left` if it is not.

  * `:y` is the vertical location of the text on its background.
    The value is either a non-negative integer or one of `:top`,
    `:middle` or `:bottom`. The default is `:middle` if `:height`
    is specified and `:top` if it is not.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  * The options `:font_weight` and `:letter_spacing` are implemented by
    wrapping the text in a [Pango markup](https://docs.gtk.org/Pango/pango_markup.html) `span`
    tag. If the `string` parameter starts with `<span` then these two
    options are ignored since this implies the user is taking full control
    of the markup.

  ### Examples

      iex> {:ok, text_image} = Image.Text.text("hello", font_size: 24)
      iex> Image.bands(text_image)
      4

      iex> {:ok, _} = Image.Text.text("ok", text_fill_color: :red)
      iex> :ok
      :ok

      iex> title = "A title that is far too long to fit in two lines at the larger size"
      iex> {:ok, image} = Image.Text.text(title, font_size: [48, 32], width: 400, max_lines: 2)
      iex> Image.width(image) <= 400
      true

  """
  @spec text(Phoenix.HTML.safe() | String.t(), Options.Text.t()) ::
          {:ok, Vimage.t()} | {:error, Image.error()}

  def text(string, options \\ []) do
    with {:ok, {image, _fit}} <- text_with_fit(string, options) do
      {:ok, image}
    end
  end

  @doc """
  Create a new image from the provided string and
  formatting options returning an image or raising
  an exception.

  `text!/2` creates an image with the
  following steps:

  * Render the text.

  * Add an optional background color.

  * Expand the background according to the required padding.

  The text can be rendered as a positive (the default)
  in which an image of the provided string is rendered
  in the provided font, weight, size, fill color and
  stroke color.

  It can also be rendered transparently in which case
  a background color is required against which the
  transparent text can be composed. If not provided,
  the background color will be black.

  After rendering the text and composing it against
  the (optional) background, the background can
  be expanded to provide some padding between the
  text and any base image onto which it is later
  composed.  The default no padding.

  ### The Pango markup language

  The text string can take advantage of
  [Pango markup language](https://docs.gtk.org/Pango/pango_markup.html) that
  provides some simple HTML-like text transformation
  capabilities. Note that some of the options to `Image.Text.text/2`,
  such as `:font_weight` and `:letter_spacing` operate by adding markup
  to the provided string.

  ### Arguments

  * `string` is any string. The string will be
    HTML-escaped to avoid malicious code injection. If you
    are completely confident that the text is safe then
    you can pass it by calling with `Phoenix.HTML.raw/1`
    on the string first.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  See also the options for `Image.Text.simple_text/2` which
  is ultimately called by this function.

  * `:font` is any font name recognised on the host system, or a
    comma-separated list of families (see "Fonts" in the module
    documentation).
    The default is "Helvetica". The system command `fc-list`
    can typically be used to see what fonts are available.

  * `:font_size` is an integer font size in pixels, or a list
    of them. The default is `50`. Given a list, the text is set at
    the largest size at which it fits in `:max_lines` lines and
    within `:height`, and at the smallest size, shortened, when it
    fits at none. A list requires `:width`.

  * `:max_lines` is the most lines the text may take when it is
    wrapped at `:width`. Text that does not fit at the smallest
    `:font_size` is cut at the end of a word (or a sentence, see
    `:shorten_at`), or between graphemes in text written without
    spaces, and `:ellipsis` is added. `text_with_fit/2` reports the
    size chosen and the text kept.
    Markup passed with `Phoenix.HTML.raw/1` is cut to the lines
    but not shortened. Words are kept whole when fitting: a word
    wider than `:width` steps the text down a size or is cut.
    Requires `:width`. The default is `nil`, meaning no limit.

  * `:ellipsis` is the string added to shortened text. The
    default is `"…"`.

  * `:shorten_at` is where text that fits at no size is cut:
    `:word` (the default) or `:sentence`. With `:sentence` the text
    keeps as many whole sentences as fit, and is cut at a word when
    not even the first one does. A sentence ends at `.`, `!`, `?`,
    `…`, `؟` or `۔` followed by a space or the end of the text, or
    at `。`, `！` or `？`. The `:ellipsis` is added either way; pass
    `ellipsis: ""` to end at the sentence's own punctuation.

  * `:font_file` is a path to any `.ttf` font file. If specified,
    the `:font` parameter is also required. On macOS it takes effect
    only when `PANGOCAIRO_BACKEND=fc` is set; see "Fonts" in the
    module documentation, which also covers `FONTCONFIG_FILE`.

  * `:font_weight` is one of `:thin`, `:ultralight`, `:light`,
    `:semilight`, `:book`, `:normal`, `:medium`, `:semibold`, `:bold`,
    `:ultrabold`, `:heavy` or `:ultraheavy`, or another name Pango has
    for one of those, such as `:regular`, `:extrabold` or `:black`. A
    name can also be a string, such as `"bold"` or `"Semi-Bold"`. It can
    also be an integer between `1` and `1_000`. The default is
    `:normal` which is equivalent to `400`.

  * `:dpi` sets the resolution of the text generation, a positive
    integer. The
    default `72` which is suitable for screen output. `300`
    may be more appropriate for printed output.

  * `:text_fill_color` is the fill color of the text.
    The default is "white". If set to `:transparent` then
    the text will be rendered transparently against
    a background. A black background will be forced if a
    `:background_fill_color` is not provided. If set to
    `:markup` then the color of each part of the text is
    taken from the Pango markup, allowing text of more than
    one color. Text with no color set in the markup is
    rendered black.

  * `:background_fill_opacity` is the opacity of the background fill, as
    any `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an integer in
    `0..255` as the same value in 8-bit notation, or `:transparent` /
    `:opaque`. The default is `0.7`.

  * `:padding` is the padding in pixels between the
    text and the edge of the background.  It can be expressed
    as a single integer integer in which case the same padding
    is applied to all four sides of the image.  It can also
    be expressed as a list of two integers like `[0, 0]`.
    The first integer will be used as the padding for the
    left and right of the image. The second integer will be used
    for the top and bottom of the image.  Another alternative is
    to pass a `t:Vix.Vips.Image.t/0` in which case the padding will be derived
    from the image dimensions such that the background covers the
    whole of the image.  The default is `[0, 0]`.

  * `:align` indicates how multiple lines of text are aligned.
    The options are `:left`, `:right` and `:center`. The default
    is `:left`.

  * `:letter_spacing` is the amount of space in pixels between each letter.
    Default is `:normal`.

  * `:background_fill_color` is the background fill color behind
    the text. The default is `:none` which indicates no
    background.

  * `:background_stroke_color` is the colour of the outline
    of the background. The default is "none".

  * `:background_stroke_width` is the integer size in pixels
    of the background border. The default is `1`.

  * `:background_stroke_opacity` is the opacity of the background
    string, as any `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an
    integer in `0..255` as the same value in 8-bit notation, or
    `:transparent` / `:opaque`. The default is `0.7`.

  * `:width` is the maximum width of the generated text image, a
    positive integer number of pixels.
    Text is wrapped at words to fit, and a word wider than `:width`
    is broken between characters. The default is calculated by the
    rendering engine based upon the font and other options.

  * `:height` is the maximum height of the generated text image, a
    positive integer number of pixels. The
    default is calculated by the rendering engine based upon the font
    and other options. `:height` may only be specified if `:width` is
    also specified.

  * `:x` is the horizontal location of the text on its background.
    The value is either a non-negative integer or one of `:left`,
    `:right` or `:center`. The default is `:center` if `:width` is
    specified and `:left` if it is not.

  * `:y` is the vertical location of the text on its background.
    The value is either a non-negative integer or one of `:top`,
    `:middle` or `:bottom`. The default is `:middle` if `:height`
    is specified and `:top` if it is not.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  * The options `:font_weight` and `:letter_spacing` are implemented by
    wrapping the text in a [Pango markup](https://docs.gtk.org/Pango/pango_markup.html) `span`
    tag. If the `string` parameter starts with `<span` then these two
    options are ignored since this implies the user is taking full control
    of the markup.

  ### Example

      iex> text_image = Image.Text.text!("hello", font_size: 24)
      iex> Image.bands(text_image)
      4

  """
  @spec text!(Phoenix.HTML.safe() | String.t(), Keyword.t()) :: Vimage.t() | no_return()
  def text!(string, options \\ []) do
    case text(string, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Creates an image from the provided text, as `text/2` does, and
  reports how the text was fitted.

  When `text/2` is given a list of font sizes or `:max_lines`, it
  chooses a size and may shorten the text. This function returns
  that choice with the image, so that a caller can record it or lay
  out other elements to match.

  ### Arguments

  * `string` is any string, or markup passed with
    `Phoenix.HTML.raw/1`, as for `text/2`.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * The options are those of `text/2`.

  ### Returns

  * `{:ok, {image, fit}}` where `fit` is a `t:fit/0` map with these
    keys:

    * `:font_size` is the size the text was set at: the size chosen
      from a list, or the `:font_size` given. It is `0` when
      `:font_size` is `0`, in which case libvips chose the size to
      fill `:height`.

    * `:text` is the text as it is shown, including the `:ellipsis`
      when it was shortened. For markup it is the markup as given.

    * `:truncated?` is `true` when the text did not fit at any size
      and was shortened, or was cut to the box where it could not be
      shortened (markup, or a box too small for one grapheme). Where
      it was cut to the box, `:text` is the whole text, without any
      blank space around it unless it is markup.

    or

  * `{:error, reason}`.

  ### Notes

  * Text given only a `:width` and `:height` is never shortened: all of
    it is drawn, at a size that fits the box. The time that takes grows
    with the square of the length of a run of characters with no spaces
    (several seconds for 16,000), so limit the length of untrusted
    text, or pass `:max_lines` or a list of sizes as `:font_size`, with
    which no more of a long text is laid out than is needed to fit it.
    Markup (`{:safe, markup}`) is laid out whole even then, and is
    cropped to the box, not shortened, when it does not fit.

  * Text, other than markup, that fits at no size but does without the
    blank space around it is set without that space rather than being
    shortened.

  * Text too large for libvips to draw is an error when there is no
    height to fit it in: neither `:height` nor `:max_lines`, or a
    `:max_lines` whose lines are themselves too tall to draw.

  ### Examples

      iex> {:ok, {_image, fit}} = Image.Text.text_with_fit("Hello", font_size: 24)
      iex> fit
      %{font_size: 24, text: "Hello", truncated?: false}

      iex> text = "The first sentence is short. The second one is much longer than that."
      iex> {:ok, {image, fit}} =
      ...>   Image.Text.text_with_fit(text,
      ...>     font_size: [40, 30],
      ...>     width: 400,
      ...>     max_lines: 1,
      ...>     shorten_at: :sentence,
      ...>     ellipsis: ""
      ...>   )
      iex> Image.width(image) <= 400
      true
      iex> fit
      %{font_size: 30, text: "The first sentence is short.", truncated?: true}

  """
  @doc since: "0.75.0"
  @spec text_with_fit(Phoenix.HTML.safe() | String.t(), Options.Text.t()) ::
          {:ok, {Vimage.t(), fit()}} | {:error, Image.error()}

  def text_with_fit(string, options \\ [])

  def text_with_fit(string, options) when is_list(options) do
    with {:ok, options} <- Options.Text.validate_options(options),
         {:ok, {text_layer, fit}} <- simple_text_with_fit(string, options),
         {:ok, with_background} <- add_background(text_layer, options),
         {:ok, with_padding} <- add_background_padding(with_background, options),
         {:ok, image} <- add_background_border(with_padding, options) do
      {:ok, {image, fit}}
    end
  end

  def text_with_fit(_string, options) do
    {:error, Options.Text.not_keyword_list(options)}
  end

  @doc """
  Creates an image from the provided text and reports how the text
  was fitted, as `text_with_fit/2` does, or raises an exception.

  ### Arguments

  * `string` is any string, or markup passed with
    `Phoenix.HTML.raw/1`, as for `text/2`.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * The options are those of `text/2`.

  ### Returns

  * `{image, fit}` as described in `text_with_fit/2`, or

  * raises an exception.

  ### Example

      iex> {_image, fit} = Image.Text.text_with_fit!("Hello", font_size: 24)
      iex> fit.font_size
      24

  """
  @doc since: "0.75.0"
  @spec text_with_fit!(Phoenix.HTML.safe() | String.t(), Options.Text.t()) ::
          {Vimage.t(), fit()} | no_return()

  def text_with_fit!(string, options \\ []) do
    case text_with_fit(string, options) do
      {:ok, result} -> result
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Creates an image from the provided text.

  This function creates an image from the text
  but does not apply a background or padding.

  ### Arguments

  * `string` is any string. The string will be
    HTML-escaped to avoid malicious code injection. If you
    are completely confident that the text is safe then
    you can pass it by calling with `Phoenix.HTML.raw/1`
    on the string first.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * `:text_fill_color` is the fill color of the text.
    The default is "white". If set to `:transparent` then
    the text will be rendered transparently against
    a background. If set to `:markup` then the color of
    each part of the text is taken from the Pango markup,
    allowing text of more than one color. Text with no
    color set in the markup is rendered black.

  * `:width` is the maximum width of the generated text image, a
    positive integer number of pixels.
    Text is wrapped at words to fit, and a word wider than `:width`
    is broken between characters. The default is calculated by the
    rendering engine based upon the font and other options.

  * `:height` is the maximum height of the generated text image, a
    positive integer number of pixels. The
    default is calculated by the rendering engine based upon the font
    and other options.

  * `:justify` is a boolean indicating whether to justify text.
    The default is `false`.

  * `:letter_spacing` is the amount of space in pixels between each letter.
    Default is `:normal`.

  * `:font` is any font recognised on the host system, or a
    comma-separated list of families (see "Fonts" in the module
    documentation).
    The default is "Helvetica". The system command `fc-list`
    can typically be used to see what fonts are available.

  * `:font_weight` is one of `:thin`, `:ultralight`, `:light`,
    `:semilight`, `:book`, `:normal`, `:medium`, `:semibold`, `:bold`,
    `:ultrabold`, `:heavy` or `:ultraheavy`, or another name Pango has
    for one of those, such as `:regular`, `:extrabold` or `:black`. A
    name can also be a string, such as `"bold"` or `"Semi-Bold"`. It can
    also be an integer between `1` and `1_000`. The default is
    `:normal` which is equivalent to `400`.

  * `:font_size` is an integer font size in pixels, or a list
    of them. The default is `50`. Given a list, the text is set at
    the largest size at which it fits in `:max_lines` lines and
    within `:height`, and at the smallest size, shortened, when it
    fits at none. A list requires `:width`. If set to `0`, libvips chooses
    the size that fills `:width` and `:height`.

  * `:max_lines` is the most lines the text may take when it is
    wrapped at `:width`. Text that does not fit at the smallest
    `:font_size` is cut at the end of a word (or a sentence, see
    `:shorten_at`), or between graphemes in text written without
    spaces, and `:ellipsis` is added. `text_with_fit/2` reports the
    size chosen and the text kept.
    Markup passed with `Phoenix.HTML.raw/1` is cut to the lines
    but not shortened. Words are kept whole when fitting: a word
    wider than `:width` steps the text down a size or is cut.
    Requires `:width`. The default is `nil`, meaning no limit.

  * `:ellipsis` is the string added to shortened text. The
    default is `"…"`.

  * `:shorten_at` is where text that fits at no size is cut:
    `:word` (the default) or `:sentence`. With `:sentence` the text
    keeps as many whole sentences as fit, and is cut at a word when
    not even the first one does. A sentence ends at `.`, `!`, `?`,
    `…`, `؟` or `۔` followed by a space or the end of the text, or
    at `。`, `！` or `？`. The `:ellipsis` is added either way; pass
    `ellipsis: ""` to end at the sentence's own punctuation.

  * `:dpi` sets the resolution of the text generation, a positive
    integer. The
    default `72` which is suitable for screen output. `300`
    may be more appropriate for printed output.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  ### Examples

      iex> {:ok, image} = Image.Text.simple_text("hi", font_size: 24)
      iex> Image.bands(image)
      4

      iex> markup = ~s(<span color="red">Red</span> <span color="blue">Blue</span>)
      iex> {:ok, image} = Image.Text.simple_text({:safe, markup}, text_fill_color: :markup)
      iex> Image.bands(image)
      4

  """
  @spec simple_text(Phoenix.HTML.safe() | String.t(), Keyword.t() | map()) ::
          {:ok, Vimage.t()} | {:error, Image.error()}
  def simple_text(string, options \\ [])

  def simple_text(string, options) when is_list(options) do
    with {:ok, options} <- Options.Text.validate_options(options) do
      simple_text(string, options)
    end
  end

  def simple_text(string, options) when Options.Text.is_validated(options) do
    with {:ok, {text_layer, _fit}} <- simple_text_with_fit(string, options) do
      {:ok, text_layer}
    end
  end

  def simple_text(_string, options) do
    {:error, invalid_options(options, :text)}
  end

  defp simple_text_with_fit(string, options) do
    with {:ok, string} <- string_or_markup(string),
         {:ok, {text_layer, fit}} <- render(string, options),
         {:ok, text_layer} <- maybe_convert_to_mask(text_layer, options) do
      {:ok, {text_layer, fit}}
    end
  end

  # The text as a string or as `{:safe, markup}`, which is all that fitting
  # and the report of it take apart: a number or an atom is its string, and
  # any other value with a `Phoenix.HTML.Safe` implementation is its markup.
  defp string_or_markup(text) do
    with {:ok, escaped} <- escape_html_text(text) do
      cond do
        is_binary(text) or is_tuple(text) -> {:ok, text}
        is_number(text) or is_atom(text) -> {:ok, to_string(text)}
        true -> {:ok, {:safe, escaped}}
      end
    end
  end

  defp maybe_convert_to_mask(text_layer, options) do
    if transparent_text?(options) do
      Image.convert_alpha_to_mask(text_layer)
    else
      {:ok, text_layer}
    end
  end

  @doc """
  Creates an image from the provided text and
  returns an image or raises an exception.

  This function creates an image from the text
  but does not apply a background or padding.

  ### Arguments

  * `string` is any string. The string will be
    HTML-escaped to avoid malicious code injection. If you
    are completely confident that the text is safe then
    you can pass it by calling with `Phoenix.HTML.raw/1`
    on the string first.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * `:text_fill_color` is the fill color of the text.
    The default is "white". If set to `:transparent` then
    the text will be rendered transparently against
    a background. If set to `:markup` then the color of
    each part of the text is taken from the Pango markup,
    allowing text of more than one color. Text with no
    color set in the markup is rendered black.

  * `:width` is the maximum width of the generated text image, a
    positive integer number of pixels.
    Text is wrapped at words to fit, and a word wider than `:width`
    is broken between characters. The default is calculated by the
    rendering engine based upon the font and other options.

  * `:height` is the maximum height of the generated text image, a
    positive integer number of pixels. The
    default is calculated by the rendering engine based upon the font
    and other options.

  * `:justify` is a boolean indicating whether to justify text.
    The default is `false`.

  * `:letter_spacing` is the amount of space in pixels between each letter.
    Default is `:normal`.

  * `:font` is any font recognised on the host system, or a
    comma-separated list of families (see "Fonts" in the module
    documentation).
    The default is "Helvetica". The system command `fc-list`
    can typically be used to see what fonts are available.

  * `:font_weight` is one of `:thin`, `:ultralight`, `:light`,
    `:semilight`, `:book`, `:normal`, `:medium`, `:semibold`, `:bold`,
    `:ultrabold`, `:heavy` or `:ultraheavy`, or another name Pango has
    for one of those, such as `:regular`, `:extrabold` or `:black`. A
    name can also be a string, such as `"bold"` or `"Semi-Bold"`. It can
    also be an integer between `1` and `1_000`. The default is
    `:normal` which is equivalent to `400`.

  * `:font_size` is an integer font size in pixels, or a list
    of them. The default is `50`. Given a list, the text is set at
    the largest size at which it fits in `:max_lines` lines and
    within `:height`, and at the smallest size, shortened, when it
    fits at none. A list requires `:width`. If set to `0`, libvips chooses
    the size that fills `:width` and `:height`.

  * `:max_lines` is the most lines the text may take when it is
    wrapped at `:width`. Text that does not fit at the smallest
    `:font_size` is cut at the end of a word (or a sentence, see
    `:shorten_at`), or between graphemes in text written without
    spaces, and `:ellipsis` is added. `text_with_fit/2` reports the
    size chosen and the text kept.
    Markup passed with `Phoenix.HTML.raw/1` is cut to the lines
    but not shortened. Words are kept whole when fitting: a word
    wider than `:width` steps the text down a size or is cut.
    Requires `:width`. The default is `nil`, meaning no limit.

  * `:ellipsis` is the string added to shortened text. The
    default is `"…"`.

  * `:shorten_at` is where text that fits at no size is cut:
    `:word` (the default) or `:sentence`. With `:sentence` the text
    keeps as many whole sentences as fit, and is cut at a word when
    not even the first one does. A sentence ends at `.`, `!`, `?`,
    `…`, `؟` or `۔` followed by a space or the end of the text, or
    at `。`, `！` or `？`. The `:ellipsis` is added either way; pass
    `ellipsis: ""` to end at the sentence's own punctuation.

  * `:dpi` sets the resolution of the text generation, a positive
    integer. The
    default `72` which is suitable for screen output. `300`
    may be more appropriate for printed output.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Notes

  * Text is wrapped only when `:width` is given, and laid
    out by Pango with no hyphenation. This function is not a
    general purpose text layout function and is suitable mostly
    for overlaying text for emphasis over another image.

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  ### Example

      iex> image = Image.Text.simple_text!("hi", font_size: 24)
      iex> Image.bands(image)
      4

  """
  @spec simple_text!(Phoenix.HTML.safe() | String.t(), Keyword.t()) ::
          Vimage.t() | no_return()
  def simple_text!(string, options \\ []) do
    case simple_text(string, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Adds a background to an image generated from
  text.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` but is expected
    to be an image generated by `Image.Text.text/2`.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * `:background_fill_color` is the background fill color behind
    the text. The default is `:none` which indicates no
    background. Note that if.

  * `:background_fill_opacity` is the opacity of the background, as any
    `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an integer in
    `0..255` as the same value in 8-bit notation, or `:transparent` /
    `:opaque`. The default is `0.7`.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  ### Example

      iex> image = Image.new!(20, 10, color: [255, 255, 255, 255], bands: 4)
      iex> {:ok, with_background} = Image.Text.add_background(image, background_fill_color: :blue)
      iex> Image.shape(with_background)
      {20, 10, 4}

  """
  @spec add_background(Vimage.t(), Keyword.t() | map()) ::
          {:ok, Vimage.t()} | {:error, Image.error()}
  def add_background(image, options \\ [])

  def add_background(%Vimage{} = image, options) when is_list(options) do
    result =
      with {:ok, options} <- Options.Text.validate_options(options) do
        add_background(image, options)
      end

    Image.Error.put_operation(result, :add_background)
  end

  # A no-op reads no other option, so a partial map is enough for it.
  def add_background(%Vimage{} = image, %{background_fill_color: :none} = _options) do
    {:ok, image}
  end

  def add_background(%Vimage{} = image, options) when Options.Text.is_validated(options) do
    with {:ok, background} <- render_background(image, options) do
      join_background(background, image, options)
    end
  end

  def add_background(image, options) do
    {:error, invalid_background_arguments(image, options, :add_background)}
  end

  @doc """
  Adds a background to an image generated from
  text returning an image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` but is expected
    to be an image generated by `Image.Text.text/2`.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * `:background_fill_color` is the background fill color behind
    the text. The default is `:none` which indicates no
    background.

  * `:background_fill_opacity` is the opacity of the background, as any
    `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an integer in
    `0..255` as the same value in 8-bit notation, or `:transparent` /
    `:opaque`. The default is `0.7`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  ### Example

      iex> image = Image.new!(20, 10, color: [255, 255, 255, 255], bands: 4)
      iex> with_background = Image.Text.add_background!(image, background_fill_color: :blue)
      iex> Image.shape(with_background)
      {20, 10, 4}

  """
  @spec add_background!(Vimage.t(), Keyword.t()) :: Vimage.t() | no_return()
  def add_background!(image, options \\ []) do
    case add_background(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Adds padding to a background to an image generated from
  text.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` but is expected
    to be an image generated by `Image.Text.add_background/2`.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * `:background_fill_color` is the background fill color behind
    the text. The default is `:none` which indicates no
    background.

  * `:background_fill_opacity` is the opacity of the background, as any
    `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an integer in
    `0..255` as the same value in 8-bit notation, or `:transparent` /
    `:opaque`. The default is `0.7`.

  * `:padding` is the padding in pixels between the
    text and the edge of the background.  It can be expressed
    as a single integer integer in which case the same padding
    is applied to all four sides of the image.  It can also
    be expressed as a list of two integers like `[0, 0]`.
    The first integer will be used as the padding for the
    left and right of the image. The second integer will be used
    for the top and bottom of the image.  Another alternative is
    to pass a `t:Vix.Vips.Image.t/0` in which case the padding will be derived
    from the image dimensions such that the background covers the
    whole of the image.  The default is `[0, 0]`.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  ### Example

      iex> image = Image.new!(20, 10, color: [255, 255, 255, 255], bands: 4)
      iex> {:ok, padded} = Image.Text.add_background_padding(image, background_fill_color: :blue, padding: 5)
      iex> Image.shape(padded)
      {30, 20, 4}

  """
  @spec add_background_padding(Vimage.t(), Keyword.t() | map()) ::
          {:ok, Vimage.t()} | {:error, Image.error()}

  def add_background_padding(image, options \\ [])

  def add_background_padding(%Vimage{} = image, options) when is_list(options) do
    result =
      with {:ok, options} <- Options.Text.validate_options(options) do
        add_background_padding(image, options)
      end

    Image.Error.put_operation(result, :add_background_padding)
  end

  def add_background_padding(%Vimage{} = image, options)
      when Options.Text.is_validated(options) do
    [padding_left, padding_top] = padding_from_options(image, options.padding)

    options =
      options
      |> Map.put_new(:background_width, Image.width(image) + padding_left * 2)
      |> Map.put_new(:background_height, Image.height(image) + padding_top * 2)

    width = Map.get(options, :background_width)
    height = Map.get(options, :background_height)
    opacity = Map.get(options, :background_fill_opacity)

    background_fill_color = Map.get(options, :background_fill_color)

    with {:ok, rgba} <- background_to_rgba(background_fill_color, opacity),
         {:ok, image} <- ensure_alpha(image) do
      Operation.embed(image, padding_left, padding_top, width, height,
        background: Enum.map(rgba, &(&1 * 1.0))
      )
    end
  end

  def add_background_padding(image, options) do
    {:error, invalid_background_arguments(image, options, :add_background_padding)}
  end

  defp ensure_alpha(image) do
    if Image.has_alpha?(image) do
      {:ok, image}
    else
      Image.add_alpha(image, :opaque)
    end
  end

  # Resolve a text background colour into an RGBA pixel in 0..255.
  # Honours the `:none` / `:transparent` aliases (which always yield a
  # fully transparent black, regardless of the opacity option) so that
  # the default text background remains invisible.
  defp background_to_rgba(color, _opacity) when color in [:none, :transparent] do
    {:ok, [0, 0, 0, 0]}
  end

  defp background_to_rgba(color, opacity)
       when is_float(opacity) and opacity >= 0.0 and opacity <= 1.0 do
    with {:ok, pixel} <-
           Image.Error.put_operation(Image.Pixel.to_srgb(color), :add_background_padding) do
      {:ok, apply_background_opacity(pixel, opacity)}
    end
  end

  @doc """
  Adds padding to a background to an image generated from
  text returning an image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` but is expected
    to be an image generated by `Image.Text.add_background/2`.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * `:background_fill_color` is the background fill color behind
    the text. The default is `:none` which indicates no
    background.

  * `:background_fill_opacity` is the opacity of the background, as any
    `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an integer in
    `0..255` as the same value in 8-bit notation, or `:transparent` /
    `:opaque`. The default is `0.7`.

  * `:padding` is the padding in pixels between the
    text and the edge of the background.  It can be expressed
    as a single integer integer in which case the same padding
    is applied to all four sides of the image.  It can also
    be expressed as a list of two integers like `[0, 0]`.
    The first integer will be used as the padding for the
    left and right of the image. The second integer will be used
    for the top and bottom of the image.  Another alternative is
    to pass a `t:Vix.Vips.Image.t/0` in which case the padding will be derived
    from the image dimensions such that the background covers the
    whole of the image.  The default is `[0, 0]`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  ### Example

      iex> image = Image.new!(20, 10, color: [255, 255, 255, 255], bands: 4)
      iex> padded = Image.Text.add_background_padding!(image, background_fill_color: :blue, padding: 5)
      iex> Image.shape(padded)
      {30, 20, 4}

  """
  @spec add_background_padding!(Vimage.t(), Keyword.t()) :: Vimage.t() | no_return()
  def add_background_padding!(image, options \\ []) do
    case add_background_padding(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  defp padding_from_options(image, %Vimage{} = base_image) do
    padding_left = div(Image.width(base_image) - Image.width(image), 2)
    padding_top = div(Image.height(base_image) - Image.height(image), 2)
    [padding_left, padding_top]
  end

  defp padding_from_options(_image, [_padding_left, _padding_top] = padding) do
    padding
  end

  @doc """
  Adds a border on an image, typically an
  image generated from a string.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * `:background_stroke_color` is the colour of the outline
    of the background. The default is ":none".

  * `:background_stroke_width` is the integer size in pixels
    of the background border. The default is `1`.

  * `:background_stroke_opacity` is the opacity of the background
    string, as any `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an
    integer in `0..255` as the same value in 8-bit notation, or
    `:transparent` / `:opaque`. The default is `0.7`.

  ### Returns

  * `{:ok, image}`, or

  * `{:error, reason}`.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  ### Example

      iex> image = Image.new!(30, 20, color: [0, 0, 255, 255], bands: 4)
      iex> {:ok, bordered} = Image.Text.add_background_border(image, background_stroke_color: :red, padding: 5)
      iex> Image.shape(bordered)
      {30, 20, 4}

  """
  @spec add_background_border(Vimage.t(), Keyword.t() | map()) ::
          {:ok, Vimage.t()} | {:error, Image.error()}
  def add_background_border(image, options \\ [])

  def add_background_border(%Vimage{} = image, options) when is_list(options) do
    result =
      with {:ok, options} <- Options.Text.validate_options(options) do
        add_background_border(image, options)
      end

    Image.Error.put_operation(result, :add_background_border)
  end

  # A no-op reads no other option, so a partial map is enough for it.
  def add_background_border(%Vimage{} = image, %{background_stroke_color: :none} = _options) do
    {:ok, image}
  end

  def add_background_border(%Vimage{} = image, %{padding: 0} = _options) do
    {:ok, image}
  end

  def add_background_border(%Vimage{} = image, options)
      when Options.Text.is_validated(options) do
    with {:ok, border} <- render_background_border(image, options) do
      Operation.composite2(image, border, :VIPS_BLEND_MODE_OVER)
    end
  end

  def add_background_border(image, options) do
    {:error, invalid_background_arguments(image, options, :add_background_border)}
  end

  @doc """
  Adds a border on an image, typically an
  image generated from a string. Returns an
  image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0`.

  * `options` is a `t:Keyword.t/0` list of options.

  ### Options

  * `:background_stroke_color` is the colour of the outline
    of the background. The default is "none".

  * `:background_stroke_width` is the integer size in pixels
    of the background border. The default is `1`.

  * `:background_stroke_opacity` is the opacity of the background
    string, as any `t:Image.Pixel.opacity/0`: a float in `0.0..1.0`, an
    integer in `0..255` as the same value in 8-bit notation, or
    `:transparent` / `:opaque`. The default is `0.7`.

  ### Returns

  * `image`, or

  * raises an exception.

  ### Notes

  * Colors may be any `t:Image.Pixel.t/0`: a CSS color name, a hex
    string such as `"#FF00FF"` or `"#FF00FF80"`, a CSS color function,
    a list of numbers or a `Color` struct. An alpha in the color is
    kept.

  ### Example

      iex> image = Image.new!(30, 20, color: [0, 0, 255, 255], bands: 4)
      iex> bordered = Image.Text.add_background_border!(image, background_stroke_color: :red, padding: 5)
      iex> Image.shape(bordered)
      {30, 20, 4}

  """
  @spec add_background_border!(Vimage.t(), Keyword.t()) :: Vimage.t() | no_return()
  def add_background_border!(image, options \\ []) do
    case add_background_border(image, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  # For transparent text we need to render the text in
  # white which is then converted later to a transparency
  # mask
  defp render_text(text, %{text_fill_color: :transparent} = options) do
    render_text(text, Map.put(options, :text_fill_color, :white))
  end

  defp render_text(text, options) do
    height = options[:height]
    width = options[:width]

    with {:ok, text_layer} <- rasterize_text(text, options),
         {:ok, text_layer} <- within_box(text_layer, width, height),
         {:ok, {x, y}} <-
           location_from_options(text_layer, options.x, options.y, width, height) do
      if width && height do
        Operation.embed(text_layer, x, y, width, height)
      else
        {:ok, text_layer}
      end
    end
  end

  # libvips can set text a pixel or two wider than `:width`, or taller than
  # `:height`, where a glyph overhangs its advance, as Persian glyphs do.
  # The overhang is cropped evenly from both sides so that the layer is
  # within the box it was asked for.
  defp within_box(layer, width, height) do
    crop_width = box_size(Image.width(layer), width)
    crop_height = box_size(Image.height(layer), height)

    if crop_width == Image.width(layer) and crop_height == Image.height(layer) do
      {:ok, layer}
    else
      left = div(Image.width(layer) - crop_width, 2)
      top = div(Image.height(layer) - crop_height, 2)
      Image.crop(layer, left, top, crop_width, crop_height)
    end
  end

  defp box_size(size, nil) do
    size
  end

  defp box_size(size, limit) do
    min(size, limit)
  end

  # The text drawn and colored, before it is placed: a layer as wide and as
  # tall as libvips set it, which can be wider than `:width` where a glyph
  # overhangs, or where a word cannot be broken when wrapping by words only.
  # A word wider than `:width` is broken between characters unless the
  # internal `:wrap` says otherwise; text whose words all fit a line is set
  # identically either way.
  defp rasterize_text(text, %{text_fill_color: :transparent} = options) do
    rasterize_text(text, Map.put(options, :text_fill_color, :white))
  end

  defp rasterize_text(text, options) do
    font = options.font <> font_size(options)

    text_options =
      [
        font: font,
        align: options.align,
        justify: options.justify,
        wrap: Map.get(options, :wrap, :VIPS_TEXT_WRAP_WORD_CHAR)
      ]
      |> maybe_add_height(options[:height])
      |> maybe_add_width(options[:width])
      |> maybe_add_dpi(options[:dpi])
      |> maybe_add_rgba(options.text_fill_color)
      |> Image.maybe_add_fontfile(options[:fontfile])

    with {:ok, text} <- maybe_add_pango_span(text, options),
         {:ok, {rendered, _}} <- Operation.text(text, text_options) do
      colorize_text(rendered, options.text_fill_color)
    end
  end

  # Text is fitted when it is given a list of sizes to try or a number of
  # lines to fit in, and rendered as it is otherwise. Either way the layer
  # comes with a report of the size it was set at and the text it shows.
  defp render(string, %{font_size: font_sizes} = options) when is_list(font_sizes) do
    fit_sizes(string, font_sizes, options)
  end

  defp render(string, %{max_lines: max_lines} = options) when is_integer(max_lines) do
    fit_sizes(string, [options.font_size], options)
  end

  defp render(string, options) do
    with {:ok, layer} <- render_string(string, options) do
      {:ok, {layer, fit_report(options.font_size, string, false)}}
    end
  end

  defp fit_report(font_size, text, truncated?) do
    %{font_size: font_size, text: text_binary(text), truncated?: truncated?}
  end

  defp text_binary({:safe, markup}) do
    IO.iodata_to_binary(markup)
  end

  defp text_binary(string) do
    string
  end

  defp render_string(string, options) do
    with {:ok, escaped} <- escape_html_text(string) do
      render_text(escaped, options)
    end
  end

  # Fitting sets words whole, so that a word too long for a line steps the
  # text down a size or shortens it rather than being broken.
  defp measure_string(string, options) do
    with {:ok, escaped} <- escape_html_text(string),
         {:ok, layer} <- rasterize_text(escaped, Map.put(options, :wrap, :VIPS_TEXT_WRAP_WORD)) do
      crop_overhang(layer, escaped, options)
    end
  end

  # A layer wider than `:width` is either a word too long for a line, which
  # does not fit, or a glyph overhanging a line, which does once cropped.
  # Breaking the words that must be broken tells them apart: an overhang
  # breaks none, so the text is set pixel for pixel as it was. (Comparing
  # heights alone is not enough: a broken word can reflow into as many
  # lines as before.)
  defp crop_overhang(layer, escaped, %{width: width} = options) when is_integer(width) do
    if Image.width(layer) <= width do
      {:ok, layer}
    else
      with {:ok, broken} <- rasterize_text(escaped, options) do
        overhang_or_overflow(layer, broken, width)
      end
    end
  end

  defp crop_overhang(layer, _escaped, _options) do
    {:ok, layer}
  end

  defp overhang_or_overflow(layer, broken, width) do
    if same_pixels?(layer, broken) do
      within_box(layer, width, nil)
    else
      {:ok, layer}
    end
  end

  defp same_pixels?(image, other) do
    Image.shape(image) == Image.shape(other) and
      VipsImage.write_to_binary(image) == VipsImage.write_to_binary(other)
  end

  # The largest size at which the text fits, else the smallest size with
  # the text shortened until it fits.
  defp fit_sizes(string, [font_size | smaller], options) do
    with {:ok, limits} <- limits(string, font_size, options) do
      string
      |> measure_leading(font_size, limits, options)
      |> fit_size(string, [font_size | smaller], limits, options)
    end
  end

  defp fit_size({:ok, {layer, true}}, string, [font_size | _smaller], _limits, options) do
    place_fitted(layer, font_size, string, false, options)
  end

  defp fit_size({:ok, {layer, false}}, string, [font_size], limits, options) do
    text = surrounded_text(string, limits)

    if is_nil(text) do
      shorten(string, font_size, limits, layer, options)
    else
      fit_sizes(text, List.wrap(options.font_size), options)
    end
  end

  defp fit_size({:ok, {_layer, false}}, string, [_font_size | smaller], _limits, options) do
    fit_sizes(string, smaller, options)
  end

  defp fit_size({:error, _reason} = error, string, _font_sizes, limits, options) do
    text = surrounded_text(string, limits)

    if is_nil(text) do
      error
    else
      fit_sizes(text, List.wrap(options.font_size), options)
    end
  end

  # The text inside the blank space around it, or `nil` when there is none.
  # Text that fits without that space is not shortened, so every size is
  # tried again without it.
  defp surrounded_text({:safe, _markup}, _limits) do
    nil
  end

  defp surrounded_text(_string, %{heights: []}) do
    nil
  end

  defp surrounded_text(string, _limits) do
    trimmed = String.trim(string)

    if trimmed not in ["", string] do
      trimmed
    end
  end

  # The text's layer and whether it fits. No more of the text is laid out
  # than shows that it does not fit: a leading part, doubled until it is the
  # whole text or does not fit, when the whole does not fit either. Laying
  # out all of a long text can take Pango time that grows with the square of
  # its length. Markup is taken apart only when the whole cannot be drawn.
  defp measure_leading({:safe, markup} = safe, font_size, limits, options) do
    case measure_string(safe, measuring_options(options, font_size)) do
      {:ok, layer} ->
        {:ok, {layer, fits?(layer, limits)}}

      {:error, _reason} = error ->
        tokens = markup_tokens(markup)

        if valid_markup?(tokens, measuring_options(options, font_size)) do
          part = &{:safe, leading_markup(tokens, &1)}
          largest_drawn(part, length(tokens), error, font_size, limits, options)
        else
          error
        end
    end
  end

  defp measure_leading(string, font_size, limits, options) do
    measure_leading(string, @leading_graphemes, font_size, limits, options)
  end

  defp measure_leading(string, count, font_size, limits, options) do
    {part, rest} = leading_part(string, count)

    # libvips has nothing to draw for a part that is all blank space.
    if rest != "" and String.trim(part) == "" do
      measure_leading(string, count * 2, font_size, limits, options)
    else
      case measure_string(part, measuring_options(options, font_size)) do
        {:ok, layer} ->
          measured_leading(layer, rest, string, count, font_size, limits, options)

        {:error, _reason} = error ->
          part = &trim_hanging_spaces(String.slice(string, 0, &1))
          largest_drawn(part, count, error, font_size, limits, options)
      end
    end
  end

  defp measured_leading(layer, rest, string, count, font_size, limits, options) do
    fits? = fits?(layer, limits)

    if rest == "" or not fits? do
      {:ok, {layer, fits?}}
    else
      measure_leading(string, count * 2, font_size, limits, options)
    end
  end

  # libvips returns an error for text too large to draw. Text that has a
  # height to fit in is then too large for that too, so the first leading
  # part that can be drawn, halving from `count`, stands in for it. When no
  # part can be drawn, or there is no height to fit in, the error stands.
  defp largest_drawn(_part, _count, error, _font_size, %{heights: []}, _options) do
    error
  end

  defp largest_drawn(_part, count, error, _font_size, _limits, _options) when count < 2 do
    error
  end

  defp largest_drawn(part, count, error, font_size, limits, options) do
    half = div(count, 2)

    case measure_string(part.(half), measuring_options(options, font_size)) do
      {:ok, layer} -> {:ok, {layer, false}}
      {:error, _reason} -> largest_drawn(part, half, error, font_size, limits, options)
    end
  end

  defp markup_tokens(markup) do
    @markup_token
    |> Regex.scan(IO.iodata_to_binary(markup))
    |> List.flatten()
  end

  # Whether markup that could not be drawn is valid and so only too large:
  # its tags and entities are, around a single character.
  defp valid_markup?(tokens, options) do
    tags = Enum.filter(tokens, &String.starts_with?(&1, "<"))

    entities =
      tokens
      |> Enum.filter(&String.starts_with?(&1, "&"))
      |> Enum.uniq()

    markup = IO.iodata_to_binary([entities, tags, "x"])
    match?({:ok, _layer}, measure_string({:safe, markup}, options))
  end

  # The first `count` tokens of markup, with the tags they leave open closed.
  defp leading_markup(tokens, count) do
    leading = Enum.take(tokens, count)

    closing =
      leading
      |> Enum.reduce([], &open_tags/2)
      |> Enum.map(&["</", &1, ">"])

    IO.iodata_to_binary([leading, closing])
  end

  defp open_tags("</" <> _rest, open) do
    Enum.drop(open, 1)
  end

  defp open_tags("<" <> _rest = tag, open) do
    case Regex.run(~r/\A<([^\s\/>!?]+).*?(\/?)>\z/su, tag) do
      [_tag, name, ""] -> [name | open]
      _other -> open
    end
  end

  defp open_tags(_text, open) do
    open
  end

  # Spaces at the end of a part hang at the end of a line in the whole text,
  # so they are not measured. Blank lines there are, since the rest of the
  # text comes after them.
  defp leading_part(string, count) do
    case String.split_at(string, count) do
      {_whole, ""} -> {string, ""}
      {part, rest} -> {trim_hanging_spaces(part), rest}
    end
  end

  defp trim_hanging_spaces(part) do
    trimmed = String.trim_trailing(part)
    size = byte_size(trimmed)
    trailing = binary_part(part, size, byte_size(part) - size)

    case List.last(:binary.matches(trailing, @line_ends)) do
      nil -> trimmed
      {position, length} -> binary_part(part, 0, size + position + length)
    end
  end

  defp place_fitted(layer, font_size, text, truncated?, options) do
    with {:ok, placed} <- place(layer, options) do
      {:ok, {placed, fit_report(font_size, text, truncated?)}}
    end
  end

  # Measured with no :height, which would have libvips choose its own size,
  # and from the top, so that the layer is the text and nothing more.
  defp measuring_options(options, font_size) do
    Map.merge(options, %{font_size: font_size, height: nil, y: :top})
  end

  # A layer fits when it is no wider than `:width` (libvips sets a word that
  # cannot be broken wider) and no taller than every height limit.
  defp fits?(layer, %{width: width, heights: heights}) do
    height = Image.height(layer)
    Image.width(layer) <= width and Enum.all?(heights, &(height <= &1))
  end

  defp limits(string, font_size, options) do
    with {:ok, lines_height} <- lines_height(string, font_size, options) do
      heights = Enum.reject([lines_height, Map.get(options, :height)], &is_nil/1)
      {:ok, %{width: options.width, heights: heights}}
    end
  end

  # How tall `:max_lines` lines are: each line holds every character the text
  # (and its ellipsis) uses, so the measure is that of the tallest line the
  # text can have, whatever the fonts its scripts are drawn from.
  defp lines_height(_string, _font_size, %{max_lines: nil}) do
    {:ok, nil}
  end

  defp lines_height(string, font_size, options) do
    sample_options =
      options
      |> measuring_options(font_size)
      |> Map.merge(%{width: nil, x: :left})

    sample = line_sample(string, options.ellipsis)

    if drawable_lines?(sample, options.max_lines, sample_options) do
      sample_height(sample, options.max_lines, sample_options)
    else
      {:ok, nil}
    end
  end

  # Laying out a great many lines only to find that they cannot be drawn is
  # slow, so whether they can is judged by the height of a few.
  defp drawable_lines?(_sample, max_lines, _options) when max_lines <= @sample_lines do
    true
  end

  defp drawable_lines?(sample, max_lines, options) do
    case sample_height(sample, @sample_lines, options) do
      {:ok, height} when is_integer(height) ->
        height * max_lines < @undrawable_height * @sample_lines

      {:ok, nil} ->
        false
    end
  end

  # A sample too wide to draw is measured in halves. When not even one
  # grapheme can be drawn on that many lines, they are taller than any text
  # that can be drawn, so they set no limit.
  defp sample_height(graphemes, max_lines, options) do
    lines =
      graphemes
      |> Enum.join()
      |> List.duplicate(max_lines)
      |> Enum.join("\n")

    case measure_string(lines, options) do
      {:ok, layer} -> {:ok, Image.height(layer)}
      {:error, _reason} -> taller_half(graphemes, max_lines, options)
    end
  end

  defp taller_half([_grapheme], _max_lines, _options) do
    {:ok, nil}
  end

  defp taller_half(graphemes, max_lines, options) do
    {left, right} = Enum.split(graphemes, div(length(graphemes), 2))

    with {:ok, left_height} when is_integer(left_height) <-
           sample_height(left, max_lines, options),
         {:ok, right_height} when is_integer(right_height) <-
           sample_height(right, max_lines, options) do
      {:ok, max(left_height, right_height)}
    end
  end

  defp line_sample(string, ellipsis) do
    text_graphemes =
      string
      |> plain_text()
      |> sample_graphemes()
      |> Enum.take(@sample_graphemes)

    graphemes = Enum.uniq(text_graphemes ++ sample_graphemes(ellipsis))

    if Enum.empty?(graphemes) do
      ["A"]
    else
      graphemes
    end
  end

  defp sample_graphemes(text) do
    text
    |> String.graphemes()
    |> Enum.reject(&(String.trim(&1) == ""))
    |> Enum.uniq()
  end

  defp plain_text({:safe, markup}) do
    markup
    |> IO.iodata_to_binary()
    |> remove_tags()
  end

  defp plain_text(string) do
    string
  end

  # A `<` with no `>` after it starts no tag, and neither does any `<` that
  # follows, so only the markup up to the last `>` is searched. Searching
  # the rest would take time that grows with the square of its length on
  # the regular expression library of OTP 26 and 27.
  defp remove_tags(markup) do
    case :binary.matches(markup, ">") do
      [] ->
        markup

      matches ->
        {last, _length} = List.last(matches)
        split = last + 1
        tagged = binary_part(markup, 0, split)
        rest = binary_part(markup, split, byte_size(markup) - split)
        String.replace(tagged, ~r/<[^>]*>/, "") <> rest
    end
  end

  # Markup is not shortened: cutting it at a word could cut through a tag.
  defp shorten({:safe, _markup} = markup, font_size, limits, layer, options) do
    clip(markup, font_size, limits, layer, options)
  end

  defp shorten(string, font_size, limits, layer, options) do
    measure = &measure_cut(&1, font_size, limits, options)

    string
    |> String.trim()
    |> searched_part(@leading_graphemes, measure)
    |> shortening_cuts(options.shorten_at)
    |> first_fitting_cut(measure)
    |> place_shortened(string, font_size, limits, layer, options)
  end

  # The part of the text a cut is looked for in: a leading part that, cut
  # there, does not fit, so that no longer cut can.
  defp searched_part(text, count, measure) do
    {part, rest} = String.split_at(text, count)

    if rest == "" do
      text
    else
      case measure.(part) do
        {_candidate, true} -> searched_part(text, count * 2, measure)
        {_candidate, false} -> part
      end
    end
  end

  defp place_shortened(nil, string, font_size, limits, layer, options) do
    clip(string, font_size, limits, layer, options)
  end

  defp place_shortened({fitted, shortened}, _string, font_size, _limits, _layer, options) do
    place_fitted(fitted, font_size, shortened, true, options)
  end

  # The ways text is shortened, in the order they are tried: at a sentence
  # when asked for, at a word, then between the first word's graphemes for
  # text written without spaces. Each is a list of pieces whose first
  # `count`, joined, are the text cut short.
  defp shortening_cuts(text, :sentence) do
    [sentences(text) | shortening_cuts(text, :word)]
  end

  defp shortening_cuts(text, :word) do
    words = List.flatten(Regex.scan(~r/\S+\s*/u, text))

    first_word =
      words
      |> List.first("")
      |> String.trim_trailing()

    [words, String.graphemes(first_word)]
  end

  # A sentence ends at a full stop, question or exclamation mark or an
  # ellipsis followed by a space or the end of the text (so that "3.14"
  # does not end one), or at a CJK full stop or mark, which no space
  # follows. Closing quotes and brackets stay with their sentence.
  defp sentences(text) do
    ~r/.*?(?:[.!?…؟۔।]+["'”’»)\]]*(?=\s|\z)|[。！？]+["'”’」』）)\]]*|\z)\s*/us
    |> Regex.scan(text)
    |> List.flatten()
    |> Enum.reject(&(&1 == ""))
  end

  defp first_fitting_cut([], _measure) do
    nil
  end

  defp first_fitting_cut([pieces | rest], measure) do
    cut = fn count ->
      pieces
      |> Enum.take(count)
      |> Enum.join()
      |> measure.()
    end

    largest = largest_fitting(1, length(pieces) - 1, cut, nil)

    if is_nil(largest) do
      first_fitting_cut(rest, measure)
    else
      largest
    end
  end

  # Text that fits at no size and no length, in a box too small for even
  # one grapheme, is cut to the box rather than returned as an error. The
  # leading part measured stands in for a text too large to draw whole.
  defp clip(text, font_size, limits, leading_layer, options) do
    case measure_string(text, measuring_options(options, font_size)) do
      {:ok, layer} -> clip_layer(layer, text, font_size, limits, options)
      {:error, _reason} -> clip_layer(leading_layer, text, font_size, limits, options)
    end
  end

  defp clip_layer(layer, text, font_size, %{width: width, heights: heights}, options) do
    width = min(Image.width(layer), width)
    height = Enum.min([Image.height(layer) | heights])

    with {:ok, clipped} <- Image.crop(layer, 0, 0, width, height) do
      place_fitted(clipped, font_size, text, true, options)
    end
  end

  defp measure_cut(text, font_size, limits, options) do
    shortened = String.replace(text, ~r/[\s\p{Pd},;:]+$/u, "") <> options.ellipsis

    # Nothing is left of a cut that is all punctuation, so a longer one is
    # tried: it fits, and is not a candidate.
    if shortened == "" do
      {nil, true}
    else
      # A part of the text has been drawn by now, so an error here is a cut
      # too large to draw.
      case measure_string(shortened, measuring_options(options, font_size)) do
        {:ok, layer} -> {{layer, shortened}, fits?(layer, limits)}
        {:error, _reason} -> {nil, false}
      end
    end
  end

  # The largest count in `low..high` whose cut fits, searched by halving on
  # the grounds that a shorter cut fits whenever a longer one does.
  defp largest_fitting(low, high, _cut, best) when low > high do
    best
  end

  defp largest_fitting(low, high, cut, best) do
    middle = div(low + high, 2)

    case cut.(middle) do
      {candidate, true} -> largest_fitting(middle + 1, high, cut, candidate)
      {_candidate, false} -> largest_fitting(low, middle - 1, cut, best)
    end
  end

  # A fitted layer is placed on a `:width` by `:height` canvas when a height
  # is given, as unfitted text is.
  defp place(layer, options) do
    height = Map.get(options, :height)

    if is_nil(height) do
      {:ok, layer}
    else
      with {:ok, {x, y}} <-
             location_from_options(layer, options.x, options.y, options.width, height) do
        Operation.embed(layer, x, y, options.width, height)
      end
    end
  end

  defp font_size(options) do
    if options.font_size > 0 do
      " #{inspect(options.font_size)}"
    else
      ""
    end
  end

  defp maybe_add_height(options, nil) do
    options
  end

  defp maybe_add_height(options, height) do
    Keyword.put(options, :height, height)
  end

  defp maybe_add_width(options, nil) do
    options
  end

  defp maybe_add_width(options, width) do
    Keyword.put(options, :width, width)
  end

  defp maybe_add_dpi(options, nil) do
    options
  end

  defp maybe_add_dpi(options, dpi) do
    Keyword.put(options, :dpi, dpi)
  end

  # `:markup` has libvips render RGBA directly so that the colors set in the
  # Pango markup survive. Any other fill color renders as a single band
  # coverage mask which is colorized afterwards.
  defp maybe_add_rgba(options, :markup) do
    Keyword.put(options, :rgba, true)
  end

  defp maybe_add_rgba(options, _text_fill_color) do
    options
  end

  # An RGBA render is already a complete four band image. A coverage mask,
  # scaled by the text color's own alpha, becomes the alpha band of a
  # layer filled with the text color.
  defp colorize_text(rendered, :markup) do
    {:ok, rendered}
  end

  defp colorize_text(text_mask, text_fill_color) do
    with {:ok, [red, green, blue | alpha]} <- Image.Pixel.to_srgb(text_fill_color),
         {:ok, color_layer} <- Image.new(text_mask, color: [red, green, blue], bands: 3),
         {:ok, text_alpha} <- text_alpha(text_mask, alpha) do
      Operation.bandjoin([color_layer, text_alpha])
    end
  end

  defp text_alpha(text_mask, [alpha]) when alpha < 255 do
    Operation.linear(text_mask, [alpha / 255], [0.0], uchar: true)
  end

  defp text_alpha(text_mask, _opaque) do
    {:ok, text_mask}
  end

  # If the text starts with a span then we assume the user is
  # determining the text format
  defp maybe_add_pango_span("<span" <> _rest = text, _options) do
    {:ok, text}
  end

  defp maybe_add_pango_span(text, options) do
    span_params =
      @span_params
      |> Enum.map(&span_param(&1, options[&1]))
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")

    if span_params == "" do
      {:ok, text}
    else
      {:ok, "<span #{span_params}>#{text}</span>"}
    end
  end

  defp span_param(:letter_spacing, letter_spacing) when is_integer(letter_spacing) do
    "letter_spacing='#{round(letter_spacing * 1024)}'"
  end

  defp span_param(:font_weight, :normal) do
    nil
  end

  defp span_param(:font_weight, font_weight)
       when is_atom(font_weight) or is_integer(font_weight) do
    "font_weight='#{font_weight}'"
  end

  defp span_param(_, _) do
    nil
  end

  defp location_from_options(image, :left, y, width, height) do
    location_from_options(image, 0, y, width, height)
  end

  defp location_from_options(image, :center, y, width, height) when is_integer(width) do
    x = div(width - Image.width(image), 2)
    location_from_options(image, x, y, width, height)
  end

  defp location_from_options(image, :right, y, width, height) when is_integer(width) do
    x = width - Image.width(image)
    location_from_options(image, x, y, width, height)
  end

  defp location_from_options(image, x, :top, width, height) do
    location_from_options(image, x, 0, width, height)
  end

  defp location_from_options(image, x, :middle, width, height) when is_integer(height) do
    y = div(height - Image.height(image), 2)
    location_from_options(image, x, y, width, height)
  end

  defp location_from_options(image, x, :bottom, width, height) when is_integer(height) do
    y = height - Image.height(image)
    location_from_options(image, x, y, width, height)
  end

  defp location_from_options(_image, _x, _y, nil, nil) do
    {:ok, {0, 0}}
  end

  defp location_from_options(_image, x_location, _y, nil, _height)
       when x_location in [:center, :right] do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :text,
       value: {:x, x_location},
       message: ":center and :right cannot be specified unless :width is also specified"
     }}
  end

  defp location_from_options(_image, _x, y_location, _width, nil)
       when y_location in [:middle, :bottom] do
    {:error,
     %Image.Error{
       reason: :invalid_option,
       operation: :text,
       value: {:y, y_location},
       message: ":middle and :bottom cannot be specified unless :height is also specified"
     }}
  end

  defp location_from_options(image, x, y, width, nil) when is_integer(width) do
    if Image.width(image) + x <= width do
      {:ok, {x, y}}
    else
      message =
        "Location [#{inspect(x)}, _] would place the text " <>
          "outside the image bounds specified"

      {:error,
       %Image.Error{reason: :out_of_bounds, operation: :text, value: {x, y}, message: message}}
    end
  end

  defp location_from_options(image, x, y, nil, height) when is_integer(height) do
    if Image.height(image) + y <= height do
      {:ok, {x, y}}
    else
      message =
        "Location [_, #{inspect(y)}] would place the text " <>
          "outside the image bounds specified"

      {:error,
       %Image.Error{reason: :out_of_bounds, operation: :text, value: {x, y}, message: message}}
    end
  end

  defp location_from_options(image, x, y, width, height)
       when is_integer(width) and is_integer(height) do
    if Image.width(image) + x <= width && Image.height(image) + y <= height do
      {:ok, {x, y}}
    else
      message =
        "Location [#{inspect(x)}, #{inspect(y)}] would place the text " <>
          "outside the image bounds specified"

      {:error,
       %Image.Error{reason: :out_of_bounds, operation: :text, value: {x, y}, message: message}}
    end
  end

  # Transparent text is a mask, so it becomes the background's alpha
  # channel. Otherwise the text is composited over the background.
  defp join_background(background, image, options) do
    if transparent_text?(options) do
      with {:ok, joined} <- Operation.bandjoin([background, image]) do
        {:ok, apply_opacity(joined, options)}
      end
    else
      Operation.composite2(background, image, :VIPS_BLEND_MODE_OVER)
    end
  end

  # Render a background rectangle and return
  # it without its alpha channel since we will
  # apply transparency from the text image

  # Don't apply a background stroke since
  # we want the stroke around the padded area.

  defp render_background(image, %{} = options) do
    width = Map.get(options, :background_width, Image.width(image))
    height = Map.get(options, :background_height, Image.height(image))
    color = options.background_fill_color
    opacity = options.background_fill_opacity

    with {:ok, color} <- background_rgba(color, opacity),
         {:ok, rectangle} <- Image.new(width, height, color: color) do
      if transparent_text?(options) do
        Operation.extract_band(rectangle, 0, n: 3)
      else
        {:ok, rectangle}
      end
    end
  end

  # Render a background border with a transparent interior so it can
  # be composed over another layer. The border lies inside the
  # background's bounds: a filled rectangle with its interior cleared.

  defp render_background_border(image, %{} = options) do
    width = Map.get(options, :background_width, Image.width(image))
    height = Map.get(options, :background_height, Image.height(image))
    stroke_width = options.background_stroke_width
    color = options.background_stroke_color
    opacity = options.background_stroke_opacity

    with {:ok, color} <- background_rgba(color, opacity),
         {:ok, frame} <- Image.new(width, height, color: color) do
      clear_interior(frame, width - 2 * stroke_width, height - 2 * stroke_width, stroke_width)
    end
  end

  defp clear_interior(frame, inner_width, inner_height, stroke_width)
       when inner_width > 0 and inner_height > 0 do
    with {:ok, interior} <- Image.new(inner_width, inner_height, color: [0, 0, 0, 0]) do
      Operation.insert(frame, interior, stroke_width, stroke_width)
    end
  end

  defp clear_interior(frame, _inner_width, _inner_height, _stroke_width) do
    {:ok, frame}
  end

  # The 8-bit RGBA of a background color drawn at an opacity. The
  # backgrounds are built from pixels rather than drawn as SVG so that
  # they work where SVG loading is unavailable or disabled.
  defp background_rgba(color, opacity) do
    with {:ok, pixel} <- Image.Error.put_operation(Image.Pixel.to_srgb(color), :text) do
      {:ok, apply_background_opacity(pixel, opacity)}
    end
  end

  defp apply_background_opacity([red, green, blue], opacity) do
    [red, green, blue, round(255 * opacity)]
  end

  defp apply_background_opacity([red, green, blue, alpha], opacity) do
    [red, green, blue, round(alpha * opacity)]
  end

  defp apply_opacity(image, options) do
    use Image.Math

    image * [1.0, 1.0, 1.0, options.background_fill_opacity]
  end

  defp transparent_text?(%{} = options) do
    Map.get(options, :text_fill_color) in [:transparent, nil]
  end

  defp escape_html_text({:safe, markup} = text) do
    if iodata?(markup) do
      markup
      |> IO.iodata_to_binary()
      |> valid_utf8(text)
    else
      invalid_text(text)
    end
  end

  defp escape_html_text(string) when is_nil(string) or is_list(string) or is_tuple(string) do
    invalid_text(string)
  end

  defp escape_html_text(string) do
    if is_nil(Phoenix.HTML.Safe.impl_for(string)) do
      invalid_text(string)
    else
      string
      |> Phoenix.HTML.html_escape()
      |> Phoenix.HTML.safe_to_string()
      |> valid_utf8(string)
    end
  end

  defp valid_utf8(markup, text) do
    if String.valid?(markup) do
      {:ok, markup}
    else
      {:error,
       %Image.Error{
         reason: :invalid_argument,
         operation: :text,
         value: text,
         message: "Invalid text #{inspect(text, limit: 4)}. It is not valid UTF-8"
       }}
    end
  end

  defp iodata?(data) when is_binary(data) do
    true
  end

  defp iodata?(data) when is_list(data) do
    iolist?(data)
  end

  defp iodata?(_data) do
    false
  end

  # An iolist may end in a binary tail as well as in [].
  defp iolist?([]) do
    true
  end

  defp iolist?(tail) when is_binary(tail) do
    true
  end

  defp iolist?([byte | rest]) when is_integer(byte) and byte in 0..255 do
    iolist?(rest)
  end

  defp iolist?([element | rest]) when is_binary(element) or is_list(element) do
    iodata?(element) and iolist?(rest)
  end

  defp iolist?(_other) do
    false
  end

  defp invalid_background_arguments(%Vimage{}, options, operation) do
    invalid_options(options, operation)
  end

  defp invalid_background_arguments(image, _options, operation) do
    %Image.Error{
      reason: :invalid_argument,
      operation: operation,
      value: image,
      message: "Expected an image. Found #{inspect(image, limit: 4)}"
    }
  end

  defp invalid_options(options, operation) do
    %Image.Error{
      reason: :invalid_argument,
      operation: operation,
      value: options,
      message:
        "Expected a keyword list of options, or the map Image.Options.Text.validate_options/1 " <>
          "returns. Found #{inspect(options, limit: 4)}"
    }
  end

  defp invalid_text(text) do
    {:error,
     %Image.Error{
       reason: :invalid_argument,
       operation: :text,
       value: text,
       message:
         "Invalid text #{inspect(text, limit: 4)}. Must be a string or Phoenix.HTML.raw/1 markup"
     }}
  end
end
