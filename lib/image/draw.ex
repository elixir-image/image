defmodule Image.Draw do
  @moduledoc """
  Functions to draw directly on a mutable image.

  **Note** that while the functions in this module
  mutate an image, the mutations are performed on
  a copy of the image so no harm will come to other
  functions maintaining a reference to the original
  image.

  What is drawn over an image may be there to hide
  part of it. So the result has no gain map, which
  makes an UltraHDR image an ordinary one, and no
  embedded thumbnail: both would still show what is
  underneath. See the
  [privacy](privacy.md#hiding-part-of-a-photo) guide.

  """

  alias Vix.Vips.Image, as: Vimage

  alias Image.Vips.Image, as: VipsImage
  alias Vix.Vips.MutableImage
  alias Image.Vips.MutableImage, as: VipsMutableImage
  alias Image.Vips.MutableOperation
  alias Image.EmbeddedPreview
  alias Image.GainMap
  alias Image.ICCProfile
  alias Image.Options

  import Image, only: :macros

  @typedoc "Bounding box returned from Image.Draw.flood/4"
  @type box :: %{
          height: non_neg_integer(),
          width: non_neg_integer(),
          top: non_neg_integer(),
          left: non_neg_integer()
        }

  @doc "Validates acceptable circle dimensions"
  defguard is_circle(cx, cy, radius)
           when is_integer(cx) and is_integer(cy) and cx >= 0 and cy >= 0 and is_integer(radius) and
                  radius > 0

  @doc "Validate a point location on an image"
  defguard is_point(left, top) when is_integer(left) and is_integer(top) and left >= 0 and top >= 0

  @doc """
  Draw a point on a mutable image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `left` is the 0-based offset from the
    left edge of the image where the point
    will be drawn.

  * `top` is the 0-based offset from the
    top edge of the image where the point
    will be drawn.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  ### Returns

  * `{:ok, image}` where `image` is the same
    type as that passed as an argument to the
    function.

  * or `{:error, reason}`.

  ### Examples

      iex> image = Image.new!(10, 10, color: :white)
      iex> {:ok, with_dot} = Image.Draw.point(image, 5, 5, color: :red)
      iex> Image.shape(with_dot)
      {10, 10, 3}

      iex> image = Image.new!(10, 10, color: :white)
      iex> {:ok, with_dot} = Image.Draw.point(image, 5, 5, color: :red)
      iex> Image.get_pixel!(with_dot, 5, 5)
      [255, 0, 0]

  """
  @doc since: "0.7.0"

  @spec point(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.point()
        ) ::
          {:ok, Vimage.t() | MutableImage.t()} | {:error, Image.error()}

  def point(image, left, top, options \\ [])

  def point(%Vimage{} = image, left, top, options)
      when is_integer(left) and is_integer(top) and left >= 0 and top >= 0 do
    with {:ok, options} <- Options.Draw.validate_options(image, :point, options) do
      VipsImage.mutate(image, fn mut_img ->
        do_rect(mut_img, left, top, 1, 1, options.color, 1, true)
      end)
    end
  end

  def point(%MutableImage{} = image, left, top, options) when is_point(left, top) do
    with {:ok, options} <- Options.Draw.validate_options(image, :point, options) do
      rect(image, left, top, 1, 1, options.color, 1, true)
    end
  end

  def point(%image_type{} = _image, left, top, _options) when is_image(image_type) do
    invalid_argument(:point, "position", {left, top}, "two non-negative integers")
  end

  @doc """
  Draw a point on a mutable image returning
  the mutated image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `left` is the 0-based offset from the
    left edge of the image where the point
    will be drawn.

  * `top` is the 0-based offset from the
    top edge of the image where the point
    will be drawn.

  * `options` is a keyword list of options.
    The default is `color: :black`.  See
    the options for `Image.Draw.point/4`.

  ### Returns

  * `image` where `image` is the same
    type as that passed as an argument to the
    function, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :white)
      iex> with_dot = Image.Draw.point!(image, 5, 5, color: :red)
      iex> Image.get_pixel!(with_dot, 5, 5)
      [255, 0, 0]

  """

  @doc since: "0.17.0"

  @spec point!(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.point()
        ) ::
          Vimage.t() | MutableImage.t() | no_return()

  def point!(image, left, top, options \\ []) do
    case point(image, left, top, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Draw a rectangle on a mutable image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `left` is the 0-based offset from the
    left edge of the image where the rectangle
    will be drawn.

  * `top` is the 0-based offset from the
    top edge of the image where the rectangle
    will be drawn.

  * `width` is the width of the rectangle.

  * `height` is the height of the rectangle.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  * `:fill` is a boolean indicating whether the
    rectangle is to be filled with `:color`. The
    default is `true`.

  * `:stroke_width` indicates the width in pixels
    of the stroke that forms the rectangle. The
    default is `1`. Values greater than `1` will
    have a negative performance impact since the
    rectangle will be draw as 4 filled rectangles
    forming each of the four sides. If `fill: true`
    is set then this options is ignored.

  ### Returns

  * `{:ok, image}` where `image` is the same
    type as that passed as an argument to the
    function, or

  * `{:error, reason}`.

  ### Examples

      iex> image = Image.new!(20, 20, color: :white)
      iex> {:ok, with_rect} = Image.Draw.rect(image, 4, 4, 10, 10, color: :red)
      iex> Image.get_pixel!(with_rect, 8, 8)
      [255, 0, 0]

      iex> image = Image.new!(20, 20, color: :white)
      iex> {:ok, with_rect} = Image.Draw.rect(image, 4, 4, 10, 10, color: :red, fill: false, stroke_width: 2)
      iex> Image.shape(with_rect)
      {20, 20, 3}

  """
  @doc since: "0.7.0"

  @spec rect(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          pos_integer(),
          pos_integer(),
          Options.Draw.rect()
        ) ::
          {:ok, Vimage.t() | MutableImage.t()} | {:error, Image.error()}

  def rect(image, left, top, width, height, options \\ [])

  def rect(%image_type{} = image, left, top, width, height, options)
      when is_image(image_type) and is_box(left, top, width, height) do
    with {:ok, options} <- Options.Draw.validate_options(image, :rect, options) do
      %{stroke_width: stroke_width, fill: fill} = options
      rect(image, left, top, width, height, options.color, stroke_width, fill)
    end
  end

  def rect(%image_type{} = _image, left, top, width, height, _options) when is_image(image_type) do
    invalid_argument(
      :rect,
      "rectangle",
      {left, top, width, height},
      "non-negative integer offsets and positive integer dimensions"
    )
  end

  # If the stroke width is 1 then use the underlying Vips call.
  # If the stroke width is > 1 then form the rectangle by drawing
  # one filled rectangle for each of the four sides.

  defp rect(%Vimage{} = image, left, top, width, height, color, stroke_width, fill) do
    Image.mutate(image, fn image ->
      do_rect(image, left, top, width, height, color, stroke_width, fill)
    end)
  end

  defp rect(%MutableImage{} = image, left, top, width, height, color, stroke_width, fill) do
    with :ok <- do_rect(image, left, top, width, height, color, stroke_width, fill) do
      {:ok, image}
    end
  end

  # do_rect/8 operates within the mutation closure and returns `:ok` or
  # the libvips error, which `Image.mutate/2` passes back to the caller.

  defp do_rect(%MutableImage{} = image, left, top, width, height, color, stroke_width, fill)
       when fill == true or stroke_width == 1 do
    image
    |> MutableOperation.draw_rect(color, left, top, width, height, fill: fill)
    |> covered(image)
  end

  defp do_rect(%MutableImage{} = image, left, top, width, height, color, stroke_width, _fill) do
    with :ok <- do_rect(image, left, top, stroke_width, height, color, 1, true),
         :ok <- do_rect(image, left, top, width, stroke_width, color, 1, true),
         :ok <-
           do_rect(image, left + width - stroke_width, top, stroke_width, height, color, 1, true) do
      do_rect(image, left, top + height - stroke_width, width, stroke_width, color, 1, true)
    end
  end

  @doc """
  Draw a rectangle on a mutable image and
  returns the mutated image or raises an
  exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `left` is the 0-based offset from the
    left edge of the image where the rectangle
    will be drawn.

  * `top` is the 0-based offset from the
    top edge of the image where the rectangle
    will be drawn.

  * `width` is the width of the rectangle.

  * `height` is the height of the rectangle.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  * `:fill` is a boolean indicating whether the
    rectangle is to be filled with `:color`. The
    default is `true`.

  * `:stroke_width` indicates the width in pixels
    of the stroke that forms the rectangle. The
    default is `1`. Values greater than `1` will
    have a negative performance impact since the
    rectangle will be draw as 4 filled rectangles
    forming each of the four sides. If `fill: true`
    is set then this options is ignored.

  ### Returns

  * `image` where `image` is the same
    type as that passed as an argument to the
    function, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> with_rect = Image.Draw.rect!(image, 4, 4, 10, 10, color: :blue)
      iex> Image.get_pixel!(with_rect, 8, 8)
      [0, 0, 255]

  """

  @doc since: "0.17.0"

  @spec rect!(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          pos_integer(),
          pos_integer(),
          Options.Draw.rect()
        ) ::
          Vimage.t() | MutableImage.t() | no_return()

  def rect!(image, left, top, width, height, options \\ []) do
    case rect(image, left, top, width, height, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Draw a circle on a mutable image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `cx` is the 0-based offset from the
    left edge of the image indicating where
    the center of the circle will be localed.

  * `cy` is the 0-based offset from the
    top edge of the image indicating where
    the center of the circle will be localed.

  * `radius` is the radius of the drawn circle.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  * `:fill` is a boolean indicating whether the
    rectangle is to be filled with `:color`. The
    default is `true`.

  * `:stroke_width` indicates the width in pixels
    of the stroke that forms the rectangle. The
    default is `1`. Values greater than `1` will
    have a negative performance impact since the
    rectangle will be draw as 4 filled rectangles
    forming each of the four sides. If `fill: true`
    is set then this options is ignored.

  ### Returns

  * `{:ok, image}` where `image` is the same
    type as that passed as an argument to the
    function.

  * or `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> {:ok, with_circle} = Image.Draw.circle(image, 10, 10, 5, color: :red)
      iex> Image.get_pixel!(with_circle, 10, 10)
      [255, 0, 0]

  """
  @doc since: "0.7.0"

  @spec circle(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.circle()
        ) ::
          {:ok, Vimage.t() | MutableImage.t()} | {:error, Image.error()}

  def circle(image, cx, cy, radius, options \\ [])

  def circle(%image_type{} = image, cx, cy, radius, options)
      when is_image(image_type) and is_circle(cx, cy, radius) do
    with {:ok, options} <- Options.Draw.validate_options(image, :circle, options) do
      %{stroke_width: stroke_width, fill: fill, color: color} = options
      circle(image, cx, cy, radius, color, stroke_width, fill)
    end
  end

  def circle(%image_type{} = _image, cx, cy, radius, _options) when is_image(image_type) do
    invalid_argument(
      :circle,
      "circle",
      {cx, cy, radius},
      "a non-negative integer centre and a positive integer radius"
    )
  end

  # When drawing a circle with a stroke_wiodth of > 1 then
  # we draw two circles and flood fill between then to simulate
  # wider stroke width.

  defp circle(%Vimage{} = image, cx, cy, radius, color, stroke_width, fill) do
    Image.mutate(image, fn image ->
      do_circle(image, cx, cy, radius, color, stroke_width, fill)
    end)
  end

  defp circle(%MutableImage{} = image, cx, cy, radius, color, stroke_width, fill) do
    with :ok <- do_circle(image, cx, cy, radius, color, stroke_width, fill) do
      {:ok, image}
    end
  end

  defp do_circle(%MutableImage{} = image, cx, cy, radius, color, stroke_width, fill)
       when stroke_width == 1 or fill == true do
    image
    |> MutableOperation.draw_circle(color, cx, cy, radius, fill: fill)
    |> covered(image)
  end

  defp do_circle(%MutableImage{} = image, cx, cy, radius, color, 2 = stroke_width, _fill) do
    with :ok <- do_circle(image, cx, cy, radius, color, 1, false) do
      do_circle(image, cx, cy, radius - stroke_width + 1, color, 1, false)
    end
  end

  defp do_circle(%MutableImage{} = image, cx, cy, radius, color, stroke_width, _fill) do
    with :ok <- do_circle(image, cx, cy, radius, color, 1, false),
         :ok <- do_circle(image, cx, cy, radius - stroke_width, color, 1, false),
         {:ok, {_image, _meta}} <- flood(image, cx - radius + 1, cy, color, false) do
      :ok
    end
  end

  @doc """
  Draw a circle on a mutable image returning
  the mutated image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `cx` is the 0-based offset from the
    left edge of the image indicating where
    the center of the circle will be localed.

  * `cy` is the 0-based offset from the
    top edge of the image indicating where
    the center of the circle will be localed.

  * `radius` is the radius of the drawn circle.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  * `:fill` is a boolean indicating whether the
    rectangle is to be filled with `:color`. The
    default is `true`.

  ### Returns

  * `image` where `image` is the same
    type as that passed as an argument to the
    function, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> with_circle = Image.Draw.circle!(image, 10, 10, 5, color: :red)
      iex> Image.get_pixel!(with_circle, 10, 10)
      [255, 0, 0]

  """
  @doc since: "0.17.0"

  @spec circle!(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.circle()
        ) ::
          Vimage.t() | MutableImage.t() | no_return()

  def circle!(image, cx, cy, radius, options \\ []) do
    case circle(image, cx, cy, radius, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Draw a line on a mutable image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `x1`, `y1` are the 0-based offsets from the `left`
    and `top` accordingly indicating the point
    at the start of the line.

  * `x2`, `y2` are the 0-based offsets from the `left`
    and `top` accordingly indicating the point
    at the end of the line.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  ### Returns

  * `{:ok, image}` where `image` is the same
    type as that passed as an argument to the
    function.

  * or `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> {:ok, with_line} = Image.Draw.line(image, 0, 0, 19, 19, color: :red)
      iex> Image.get_pixel!(with_line, 0, 0)
      [255, 0, 0]

  """
  @doc since: "0.7.0"

  @spec line(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.line()
        ) ::
          {:ok, Vimage.t() | MutableImage.t()} | {:error, Image.error()}

  def line(image, x1, y1, x2, y2, options \\ [])

  def line(%Vimage{} = image, x1, y1, x2, y2, options)
      when is_integer(x1) and is_integer(y1) and x1 >= 0 and y1 >= 0 and
             is_integer(x2) and is_integer(y2) and x2 >= 0 and y2 >= 0 do
    with {:ok, options} <- Options.Draw.validate_options(image, :line, options) do
      Image.mutate(image, fn mut_img ->
        do_line(mut_img, x1, y1, x2, y2, options)
      end)
    end
  end

  def line(%MutableImage{} = image, x1, y1, x2, y2, options)
      when is_integer(x1) and is_integer(y1) and x1 >= 0 and y1 >= 0 and
             is_integer(x2) and is_integer(y2) and x2 >= 0 and y2 >= 0 do
    with {:ok, options} <- Options.Draw.validate_options(image, :line, options) do
      do_line(image, x1, y1, x2, y2, options)
    end
  end

  def line(%image_type{} = _image, x1, y1, x2, y2, _options) when is_image(image_type) do
    invalid_argument(:line, "line", {x1, y1, x2, y2}, "four non-negative integers")
  end

  defp do_line(%MutableImage{} = image, x1, y1, x2, y2, options) do
    drawn = MutableOperation.draw_line(image, options.color, x1, y1, x2, y2)

    with :ok <- covered(drawn, image) do
      {:ok, image}
    end
  end

  @doc """
  Draw a line on a mutable image returning
  the mutated image or raising an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `x1`, `y1` are the 0-based offsets from the `left`
    and `top` accordingly indicating the point
    at the start of the line.

  * `x2`, `y2` are the 0-based offsets from the `left`
    and `top` accordingly indicating the point
    at the end of the line.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  ### Returns

  * `image` where `image` is the same
    type as that passed as an argument to the
    function, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> with_line = Image.Draw.line!(image, 0, 0, 19, 19, color: :red)
      iex> Image.get_pixel!(with_line, 0, 0)
      [255, 0, 0]

  """
  @doc since: "0.17.0"

  @spec line!(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.line()
        ) ::
          Vimage.t() | MutableImage.t() | no_return()

  def line!(image, x1, y1, x2, y2, options \\ []) do
    case line(image, x1, y1, x2, y2, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Draw one image over the top of a mutable
  image.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `sub_image` is any `t:Vix.Vips.Image.t/0` that
    is drawn on top of `image`. Unless `:mode` is `:add`, it is
    converted to the ICC profile of `image`, so it keeps its colors.

  * `left` is the 0-based offset from the
    left edge of the image where the sub-image
    will be drawn.

  * `top` is the 0-based offset from the
    top edge of the image where the sub-image
    will be drawn.

  * `options` is a keyword list of options.

  ### Options

  * `:mode` is how the pixels of `sub_image` are combined
    with those of `image`. `:set` replaces them and `:add`
    adds to them. The default is `:set`.

  ### Returns

  * `{:ok, image}` where `image` is the same
    type as that passed as an argument to the
    function.

  * or `{:error, reason}`.

  ### Example

      iex> base = Image.new!(20, 20, color: :white)
      iex> sub_image = Image.new!(5, 5, color: :red)
      iex> {:ok, composed} = Image.Draw.image(base, sub_image, 2, 2)
      iex> Image.get_pixel!(composed, 3, 3)
      [255, 0, 0]

  """
  @doc since: "0.7.0"

  @spec image(
          Vimage.t() | MutableImage.t(),
          Vimage.t(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.image()
        ) ::
          {:ok, Vimage.t() | MutableImage.t()} | {:error, Image.error()}

  def image(image, sub_image, left, top, options \\ [])

  def image(%Vimage{} = image, %Vimage{} = sub_image, left, top, options)
      when is_integer(top) and is_integer(left) and left >= 0 and top >= 0 do
    # Options are validated before entering the mutate callback so that
    # a validation error returns {:error, _} rather than escaping from
    # Image.mutate/2.
    with {:ok, options} <- Options.Draw.validate_options(image, :image, options),
         {:ok, sub_image} <- match_colors(sub_image, image, options) do
      Image.mutate(image, fn mut_img ->
        do_image(mut_img, sub_image, left, top, options)
      end)
    end
  end

  def image(%MutableImage{} = image, %Vimage{} = sub_image, left, top, options)
      when is_integer(top) and is_integer(left) and top >= 0 and left >= 0 do
    with {:ok, options} <- Options.Draw.validate_options(image, :image, options),
         {:ok, base} <- profile_holder(image),
         {:ok, sub_image} <- match_colors(sub_image, base, options) do
      do_image(image, sub_image, left, top, options)
    end
  end

  def image(%image_type{} = _image, sub_image, left, top, _options) when is_image(image_type) do
    invalid_argument(
      :image,
      "image placement",
      {sub_image, left, top},
      "an image and two non-negative integers"
    )
  end

  # The pixels that replace others are given the colors of the image they go
  # into. Those that are added to others are amounts, not colors.
  defp match_colors(sub_image, image, options) do
    if Map.get(options, :mode) == :VIPS_COMBINE_MODE_ADD do
      {:ok, sub_image}
    else
      ICCProfile.match(sub_image, image)
    end
  end

  # An image of one pixel with the profile of a mutable image, whose own
  # pixels could only be read from a copy.
  defp profile_holder(image) do
    case VipsMutableImage.get(image, "icc-profile-data") do
      {:ok, profile} -> ICCProfile.holder(profile)
      {:error, _no_profile} -> Image.new(1, 1, color: :black)
    end
  end

  defp do_image(%MutableImage{} = image, %Vimage{} = sub_image, left, top, options) do
    drawn = MutableOperation.draw_image(image, sub_image, left, top, Map.to_list(options))

    with :ok <- covered(drawn, image) do
      {:ok, image}
    end
  end

  @doc """
  Draw one image over the top of a mutable
  image or raises an exception.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `sub_image` is any `t:Vix.Vips.Image.t/0` that
    is drawn on top of `image`. Unless `:mode` is `:add`, it is
    converted to the ICC profile of `image`, so it keeps its colors.

  * `left` is the 0-based offset from the
    left edge of the image where the sub-image
    will be drawn.

  * `top` is the 0-based offset from the
    top edge of the image where the sub-image
    will be drawn.

  * `options` is a keyword list of options.

  ### Options

  * `:mode` is how the pixels of `sub_image` are combined
    with those of `image`. `:set` replaces them and `:add`
    adds to them. The default is `:set`.

  ### Returns

  * `image` where `image` is the same
    type as that passed as an argument to the
    function.

  * raises an exception.

  ### Example

      iex> base = Image.new!(20, 20, color: :white)
      iex> sub_image = Image.new!(5, 5, color: :red)
      iex> composed = Image.Draw.image!(base, sub_image, 2, 2)
      iex> Image.get_pixel!(composed, 3, 3)
      [255, 0, 0]

  """
  @doc since: "0.25.0"

  @spec image!(
          Vimage.t() | MutableImage.t(),
          Vimage.t(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.image()
        ) ::
          Vimage.t() | MutableImage.t() | no_return()

  def image!(%image_type{} = image, %Vimage{} = sub_image, left, top, options \\ [])
      when is_image(image_type) do
    case image(image, sub_image, left, top, options) do
      {:ok, image} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Flood-fill image with color, starting at position
  `left`, `top`.

  The filled area is bounded by pixels that are equal to
  the `:colour`. That is, it searches for pixels enclosed
  by an edge of `:color`.

  If `:equal` is `true`, it instead searches for pixels
  which are equal to the start point and fills them with
  `:color`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `left` is the 0-based offset from the
    left edge of the image where the flood
    will be drawn.

  * `top` is the 0-based offset from the
    top edge of the image where the flood will
    drawn.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  ### Returns

  * `{:ok, {image, box}}` where `image` is the same type as
    that passed as an argument to the function and `box` is a
    map with the keys `:left`, `:top`, `:width` and `:height`
    giving the 0-based offsets and the dimensions in pixels of
    the flooded area, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(10, 10, color: :white)
      iex> {:ok, {flooded, box}} = Image.Draw.flood(image, 0, 0, color: :green, equal: true)
      iex> Image.get_pixel!(flooded, 5, 5)
      [0, 128, 0]
      iex> box
      %{left: 0, top: 0, width: 10, height: 10}

  """
  @doc since: "0.7.0"

  @spec flood(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.flood()
        ) ::
          {:ok, {Vimage.t() | MutableImage.t(), box()}} | {:error, Image.error()}

  def flood(image, left, top, options \\ [])

  def flood(%image_type{} = image, left, top, options)
      when is_image(image_type) and is_point(left, top) do
    with {:ok, options} <- Options.Draw.validate_options(image, :flood, options) do
      flood(image, left, top, options.color, options.equal)
    end
  end

  def flood(%image_type{} = _image, left, top, _options) when is_image(image_type) do
    invalid_argument(:flood, "position", {left, top}, "two non-negative integers")
  end

  defp flood(%Vimage{} = image, left, top, color, equal) do
    Image.mutate(image, fn image ->
      flood(image, left, top, color, equal)
    end)
  end

  defp flood(%MutableImage{} = image, left, top, color, equal) do
    with {:ok, {%{} = box}} <-
           MutableOperation.draw_flood(image, color, left, top, equal: equal),
         :ok <- covered(:ok, image) do
      {:ok, {image, box}}
    end
  end

  @doc """
  Flood-fill image with color, starting at position
  `top`, `left` or raise an exception.

  The filled area is bounded by pixels that are equal to
  the `:colour`. That is, it searches for pixels enclosed
  by an edge of `:color`.

  If `:equal` is `true`, it instead searches for pixels
  which are equal to the start point and fills them with
  `:color`.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the rectangle
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a `t:Vix.Vips.MutableImage.t/0`
    and then mutated.

  * `left` is the 0-based offset from the
    left edge of the image where the flood
    will be drawn.

  * `top` is the 0-based offset from the
    top edge of the image where the flood will
    drawn.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` defines the color of the point. This
    can be specified as a single integer which will
    be applied to all bands, or a list of
    integers representing the color for each
    band. The color can also be supplied as a CSS color
    name as a string or atom. For example: `:misty_rose`.
    Lastly, it can also be supplied as a hex string of
    the form `#rrggbb`. See `Color.new/2` from the Color library.

  ### Returns

  * `image` where `image` is the same
    type as that passed as an argument to the
    function, or

  * raises an exception.

  ### Example

      iex> image = Image.new!(10, 10, color: :white)
      iex> flooded = Image.Draw.flood!(image, 0, 0, color: :green, equal: true)
      iex> Image.get_pixel!(flooded, 5, 5)
      [0, 128, 0]

  """
  @doc since: "0.24.0"

  @spec flood!(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.flood()
        ) ::
          Vimage.t() | MutableImage.t() | no_return()

  def flood!(image, left, top, options \\ []) do
    case flood(image, left, top, options) do
      {:ok, {image, _location}} -> image
      {:error, reason} -> raise Image.Error, reason
    end
  end

  @doc """
  Draws a color on an image through a mask.

  The mask says how much of the color reaches each pixel: `0`
  leaves the image unchanged, `255` paints the color fully and
  values in between blend the two.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or a
    `t:Vix.Vips.MutableImage.t/0` upon which the mask
    will be drawn. If `image` is a `t:Vix.Vips.MutableImage.t/0`
    it will be mutated directly. If `image` is a
    `t:Vix.Vips.Image.t/0` it will be copied to a
    `t:Vix.Vips.MutableImage.t/0` and then mutated.

  * `mask` is a single-band, 8-bit unsigned
    `t:Vix.Vips.Image.t/0`.

  * `x` is the 0-based offset from the left edge of
    `image` where the mask is placed.

  * `y` is the 0-based offset from the top edge of
    `image` where the mask is placed.

  * `options` is a keyword list of options.
    The default is `color: :black`.

  ### Options

  * `:color` is the color drawn through the mask. It is
    any color accepted by `Image.Pixel.to_pixel/3`, converted
    to the color space of `image`.

  ### Returns

  * `{:ok, image}` where `image` is the same
    type as that passed as an argument to the
    function, or

  * `{:error, reason}`.

  ### Example

      iex> base = Image.new!(20, 20, color: :white)
      iex> mask = Image.new!(5, 5, color: 255, bands: 1)
      iex> {:ok, masked} = Image.Draw.mask(base, mask, 2, 2, color: :red)
      iex> Image.get_pixel!(masked, 3, 3)
      [255, 0, 0]
      iex> Image.get_pixel!(masked, 10, 10)
      [255, 255, 255]

  """
  @doc since: "0.7.0"

  @spec mask(
          Vimage.t() | MutableImage.t(),
          Vimage.t(),
          non_neg_integer(),
          non_neg_integer(),
          Options.Draw.mask()
        ) ::
          {:ok, Vimage.t() | MutableImage.t()} | {:error, Image.error()}

  def mask(image, mask, x, y, options \\ [])

  def mask(%Vimage{} = image, %Vimage{} = mask, x, y, options)
      when is_integer(x) and is_integer(y) and x >= 0 and y >= 0 do
    with {:ok, options} <- Options.Draw.validate_options(image, :mask, options) do
      Image.mutate(image, fn mut_img ->
        do_mask(mut_img, mask, x, y, options)
      end)
    end
  end

  def mask(%MutableImage{} = image, %Vimage{} = mask, x, y, options)
      when is_integer(x) and is_integer(y) and x >= 0 and y >= 0 do
    with {:ok, options} <- Options.Draw.validate_options(image, :mask, options),
         :ok <- do_mask(image, mask, x, y, options) do
      {:ok, image}
    end
  end

  def mask(%image_type{} = _image, mask, x, y, _options) when is_image(image_type) do
    invalid_argument(
      :mask,
      "mask placement",
      {mask, x, y},
      "a single-band image and two non-negative integers"
    )
  end

  @doc """
  Smudge a section of an image.

  Each pixel in the area given by `left`, `top`, `width` and
  `height` is replaced by the average of the surrounding 3x3
  pixels.

  ### Arguments

  * `image` is any `t:Vix.Vips.Image.t/0` or
    `t:Vix.Vips.MutableImage.t/0`.

  * `left` is the zero-based offset from the left of the image
    of the area to smudge.

  * `top` is the zero-based offset from the top of the image of
    the area to smudge.

  * `width` is the width in pixels of the area to smudge.

  * `height` is the height in pixels of the area to smudge.

  * `options` is a keyword list of options.

  ### Options

  * There are currently no options.

  ### Returns

  * `{:ok, smudged_image}`, or

  * `{:error, reason}`.

  ### Example

      iex> image = Image.new!(20, 20, color: :white)
      iex> {:ok, smudged} = Image.Draw.smudge(image, 2, 2, 5, 5)
      iex> Image.shape(smudged)
      {20, 20, 3}

  """
  @doc since: "0.7.0"

  @spec smudge(
          Vimage.t() | MutableImage.t(),
          non_neg_integer(),
          non_neg_integer(),
          pos_integer(),
          pos_integer(),
          Options.Draw.smudge()
        ) ::
          {:ok, Vimage.t() | MutableImage.t()} | {:error, Image.error()}

  def smudge(image, left, top, width, height, options \\ [])

  def smudge(%Vimage{} = image, left, top, width, height, options)
      when is_integer(left) and is_integer(top) and left >= 0 and top >= 0 and
             is_integer(width) and is_integer(height) and width > 0 and height > 0 do
    with {:ok, _options} <- Options.Draw.validate_options(image, :smudge, options) do
      Image.mutate(image, fn mut_img ->
        do_smudge(mut_img, left, top, width, height)
      end)
    end
  end

  def smudge(%MutableImage{} = image, left, top, width, height, options)
      when is_integer(left) and is_integer(top) and left >= 0 and top >= 0 and
             is_integer(width) and is_integer(height) and width > 0 and height > 0 do
    with {:ok, _options} <- Options.Draw.validate_options(image, :smudge, options),
         :ok <- do_smudge(image, left, top, width, height) do
      {:ok, image}
    end
  end

  def smudge(%image_type{} = _image, left, top, width, height, _options)
      when is_image(image_type) do
    invalid_argument(
      :smudge,
      "area",
      {left, top, width, height},
      "non-negative integer offsets and positive integer dimensions"
    )
  end

  defp do_mask(%MutableImage{} = image, mask, x, y, options) do
    image
    |> MutableOperation.draw_mask(options.color, mask, x, y)
    |> covered(image)
  end

  defp do_smudge(%MutableImage{} = image, left, top, width, height) do
    image
    |> MutableOperation.draw_smudge(left, top, width, height)
    |> covered(image)
  end

  # What was drawn over would still show in the gain map of the image and in
  # its previews, so they go. An error passes through untouched.
  defp covered(:ok, image) do
    with :ok <- GainMap.remove_from(image) do
      EmbeddedPreview.remove(image)
    end
  end

  defp covered(error, _image) do
    error
  end

  defp invalid_argument(operation, name, value, expected) do
    {:error,
     %Image.Error{
       reason: :invalid_argument,
       operation: operation,
       value: value,
       message: "Invalid #{name} #{inspect(value, limit: 4)}. Must be #{expected}"
     }}
  end
end
