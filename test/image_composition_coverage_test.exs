defmodule Image.CompositionCoverageTest do
  use ExUnit.Case, async: true

  import Image.TestSupport
  alias Vix.Vips.Image, as: Vimage

  # A green base with a red square composed at (15, 15) gives a
  # scene with a known chroma (green) background and a known
  # foreground color for chroma and replacement tests.
  defp scene do
    base = Image.new!(40, 40, color: :green)
    foreground = Image.new!(10, 10, color: :red)

    base
    |> Image.compose!(foreground, x: 15, y: 15)
    |> Image.flatten!()
  end

  describe "Image.compose/3 with a single overlay" do
    setup do
      base = Image.new!(40, 40, color: :green)
      overlay = Image.new!(10, 10, color: :red)
      {:ok, %{base: base, overlay: overlay}}
    end

    test "composes at integer offsets", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay, x: 15, y: 15)
      assert Image.get_pixel!(composed, 20, 20) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 0, 0) == [0, 128, 0, 255]
    end

    test "composes with keyword positions", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay, x: :left, y: :top)
      assert Image.get_pixel!(composed, 0, 0) == [255, 0, 0, 255]

      assert {:ok, composed} = Image.compose(base, overlay, x: :right, y: :bottom)
      assert Image.get_pixel!(composed, 39, 39) == [255, 0, 0, 255]
    end

    test "centers the overlay by default", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay)
      assert Image.get_pixel!(composed, 20, 20) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 5, 5) == [0, 128, 0, 255]
    end

    test "negative offsets are relative to the right and bottom", %{
      base: base,
      overlay: overlay
    } do
      # x = base_width - overlay_width + x, so the overlay is
      # placed at {20, 20} for a -10 offset.
      assert {:ok, composed} = Image.compose(base, overlay, x: -10, y: -10)
      assert Image.get_pixel!(composed, 25, 25) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 35, 35) == [0, 128, 0, 255]
    end

    test "accepts a :blend_mode", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} = Image.compose(base, overlay, blend_mode: :multiply)
    end

    test "returns an error for an unknown blend mode", %{base: base, overlay: overlay} do
      assert {:error,
              %Image.Error{
                reason: :unknown_blend_mode,
                value: :bogus,
                message: "Unknown blend mode. Found :bogus"
              }} =
               Image.compose(base, overlay, blend_mode: :bogus)
    end

    test "compose!/3 returns an image", %{base: base, overlay: overlay} do
      assert %Vimage{} = Image.compose!(base, overlay, x: 1, y: 1)
    end

    test "compose!/3 raises for an unknown blend mode", %{base: base, overlay: overlay} do
      assert_raise Image.Error, fn ->
        Image.compose!(base, overlay, blend_mode: :bogus)
      end
    end
  end

  describe "Image.rounded/2, Image.squircle/2 and Image.circle/2" do
    test "rounded/2 returns an error for an invalid radius" do
      image = Image.new!(40, 40, color: :red)

      for radius <- [-1, :bogus, "10\"/><rect"] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:radius, ^radius}}} =
                 Image.rounded(image, radius: radius)
      end
    end

    test "transform_matrix/3 returns an error for an invalid quadrilateral" do
      image = Image.new!(40, 40, color: :red)
      square = [{0, 0}, {39, 0}, {39, 39}, {0, 39}]

      assert {:error, %Image.Error{reason: :invalid_quadrilateral}} =
               Image.transform_matrix(image, [{0, 0}], square)

      assert {:error, %Image.Error{reason: :invalid_quadrilateral}} =
               Image.transform_matrix(image, square, [{0, 0}, {1, 0}, {1, 1}, {:x, 1}])
    end

    test "rounded/2 adds an alpha band with transparent corners" do
      image = Image.new!(30, 20, color: :red)
      assert {:ok, rounded} = Image.rounded(image, radius: 8)

      assert Image.shape(rounded) == {30, 20, 4}
      assert Image.get_pixel!(rounded, 0, 0) == [255, 0, 0, 0]
      assert Image.get_pixel!(rounded, 15, 10) == [255, 0, 0, 255]
    end

    test "rounded/2 preserves an existing alpha band" do
      image = Image.open!(image_path("penguin_with_alpha.png"))
      assert {:ok, rounded} = Image.rounded(image)
      assert Image.bands(rounded) == 4
    end

    test "rounded!/2 returns an image" do
      assert %Vimage{} = Image.rounded!(Image.new!(20, 20, color: :red))
    end

    test "squircle/2 adds an alpha band" do
      image = Image.new!(30, 30, color: :red)
      assert {:ok, squircled} = Image.squircle(image, radius: 20)

      assert Image.shape(squircled) == {30, 30, 4}
      assert Image.get_pixel!(squircled, 0, 0) == [255, 0, 0, 0]
      assert Image.get_pixel!(squircled, 15, 15) == [255, 0, 0, 255]
    end

    test "squircle/2 has the same shape at every size" do
      gauges =
        for size <- [30, 64, 180, 512] do
          {:ok, squircled} = Image.squircle(Image.new!(size, size, color: :red))
          {_image, alpha} = Image.split_alpha(squircled)
          inset = Enum.find(0..div(size, 2), &(hd(Image.get_pixel!(alpha, &1, &1)) > 127))
          1 - 2 * inset / size
        end

      # The Apple icon shape the defaults approximate has a gauge of 0.809.
      for gauge <- gauges do
        assert_in_delta gauge, 0.809, 0.02
      end
    end

    test "squircle/2 keeps the long sides of a wide image straight" do
      {:ok, squircled} = Image.squircle(Image.new!(360, 120, color: :red))
      {_image, alpha} = Image.split_alpha(squircled)

      # The default radius is 46.2% of the 120-pixel height, so the top
      # edge is straight from x = 56 to x = 304.
      for x <- [60, 120, 180, 240, 300] do
        assert Image.get_pixel!(alpha, x, 0) == [255]
      end

      assert Image.get_pixel!(alpha, 0, 0) == [0]
    end

    test "squircle/2 reduces a radius larger than half the shorter side" do
      {:ok, squircled} = Image.squircle(Image.new!(30, 30, color: :red), radius: 100)
      {_image, alpha} = Image.split_alpha(squircled)

      # The curve meets each edge at its midpoint, with no spike beyond it.
      assert hd(Image.get_pixel!(alpha, 15, 0)) > 200
      assert hd(Image.get_pixel!(alpha, 0, 15)) > 200
      assert Image.get_pixel!(alpha, 1, 1) == [0]
    end

    test "squircle/2 with an exponent of 2 has circular corners" do
      {:ok, squircled} =
        Image.squircle(Image.new!(100, 100, color: :red), radius: 50, exponent: 2)

      {:ok, circle} = Image.circle(Image.new!(100, 100, color: :red))
      {_image, squircle_alpha} = Image.split_alpha(squircled)
      {_image, circle_alpha} = Image.split_alpha(circle)

      {:ok, difference} = Image.Math.subtract(squircle_alpha, circle_alpha)
      {:ok, mean} = Image.average(Image.Math.abs!(difference))
      assert hd(mean) < 2
    end

    test "squircle/2 returns an error for an invalid radius or exponent" do
      image = Image.new!(30, 30, color: :red)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:radius, -1}}} =
               Image.squircle(image, radius: -1)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:radius, "big"}}} =
               Image.squircle(image, radius: "big")

      assert {:error, %Image.Error{reason: :invalid_option, value: {:exponent, 0}}} =
               Image.squircle(image, exponent: 0)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:exponent, nil}}} =
               Image.squircle(image, exponent: nil)
    end

    test "squircle!/2 returns an image" do
      assert %Vimage{} = Image.squircle!(Image.new!(30, 30, color: :red))
    end

    test "circle/2 center-crops to a square and masks" do
      image = Image.new!(30, 20, color: :red)
      assert {:ok, circle} = Image.circle(image)

      assert Image.shape(circle) == {20, 20, 4}
      assert Image.get_pixel!(circle, 0, 0) == [255, 0, 0, 0]
      assert Image.get_pixel!(circle, 10, 10) == [255, 0, 0, 255]
    end

    test "circle/2 preserves an existing alpha band" do
      image = Image.open!(image_path("penguin_with_alpha.png"))
      assert {:ok, circle} = Image.circle(image)
      assert Image.bands(circle) == 4
    end

    test "circle!/2 returns an image" do
      assert %Vimage{} = Image.circle!(Image.new!(20, 20, color: :red))
    end
  end

  describe "Image.convert_alpha_to_mask/1" do
    test "extracts and inverts the alpha band" do
      image = Image.open!(image_path("penguin_with_alpha.png"))
      assert {:ok, mask} = Image.convert_alpha_to_mask(image)
      assert Image.bands(mask) == 1
    end

    test "returns an error when there is no alpha band" do
      image = Image.new!(10, 10, color: :red)

      assert {:error, %Image.Error{reason: :no_alpha_band, message: "Image has no alpha band"}} =
               Image.convert_alpha_to_mask(image)
    end

    test "convert_alpha_to_mask!/1 raises when there is no alpha band" do
      image = Image.new!(10, 10, color: :red)

      assert_raise Image.Error, fn ->
        Image.convert_alpha_to_mask!(image)
      end
    end
  end

  describe "Image.chroma_color/1, chroma_mask/2 and chroma_key/2" do
    test "chroma_color/1 samples the top left of the image" do
      assert Image.chroma_color(scene()) == {:ok, [0, 128, 0]}
    end

    test "chroma_color!/1 returns the color unwrapped" do
      assert Image.chroma_color!(scene()) == [0, 128, 0]
    end

    test "chroma_color!/1 raises when chroma_color/1 errors" do
      # JPEG with a readable header, but truncated so opening it
      # succeeds, but reading pixels fails
      whole = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))
      image = Image.from_binary!(binary_part(whole, 0, div(byte_size(whole), 2)))

      assert_raise Image.Error, fn -> Image.chroma_color!(image) end
    end

    test "chroma_mask/2 with the default :auto color masks the background" do
      assert {:ok, mask} = Image.chroma_mask(scene())

      assert Image.bands(mask) == 1
      assert Image.get_pixel!(mask, 0, 0) == [0]
      assert Image.get_pixel!(mask, 20, 20) == [255]
    end

    test "chroma_mask/2 with an explicit color and threshold" do
      assert {:ok, mask} = Image.chroma_mask(scene(), color: :green, threshold: 20)

      assert Image.get_pixel!(mask, 0, 0) == [0]
      assert Image.get_pixel!(mask, 20, 20) == [255]
    end

    test "chroma_mask/2 with a color range" do
      assert {:ok, mask} =
               Image.chroma_mask(scene(),
                 greater_than: [0, 100, 0],
                 less_than: [50, 255, 50]
               )

      assert Image.bands(mask) == 1
      assert Image.get_pixel!(mask, 20, 20) == [255]
    end

    test "chroma_mask/2 returns an error for an invalid threshold" do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.chroma_mask(scene(), threshold: -5)
    end

    test "chroma_mask!/2 raises for an invalid option" do
      assert_raise Image.Error, fn ->
        Image.chroma_mask!(scene(), color: :bogus_color)
      end
    end

    test "chroma_key/2 adds an alpha band masking the chroma color" do
      assert {:ok, keyed} = Image.chroma_key(scene(), color: :green, threshold: 20)

      assert Image.bands(keyed) == 4
      assert Image.get_pixel!(keyed, 0, 0) == [0, 128, 0, 0]
      assert Image.get_pixel!(keyed, 20, 20) == [255, 0, 0, 255]
    end

    test "chroma_key/2 returns an error for an invalid option" do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.chroma_key(scene(), color: :bogus_color)
    end

    test "chroma_key!/2 returns an image" do
      assert %Vimage{} = Image.chroma_key!(scene())
    end

    test "chroma_key!/2 raises for an invalid option" do
      assert_raise Image.Error, fn ->
        Image.chroma_key!(scene(), threshold: -1)
      end
    end

    test "chroma_mask!/2 with default options" do
      image = Image.open!(image_path("chroma_key/greenscreen.jpg"))
      assert %Vimage{} = Image.chroma_mask!(image)
    end
  end

  describe "Image.replace_color/2" do
    test "replaces a color selected by threshold" do
      image = Image.new!(10, 10, color: :red)

      assert {:ok, replaced} = Image.replace_color(image, color: :red, replace_with: :blue)
      assert Image.get_pixel!(replaced, 5, 5) == [0, 0, 255]
    end

    test "replaces a color with blending" do
      assert {:ok, replaced} =
               Image.replace_color(scene(),
                 color: :green,
                 replace_with: :white,
                 blend: true
               )

      assert Image.get_pixel!(replaced, 0, 0) == [255, 255, 255]
    end

    test "returns an error for an invalid option" do
      assert {:error, %Image.Error{}} =
               Image.replace_color(scene(), color: :bogus_color)
    end

    test "replace_color!/2 returns an image" do
      image = Image.new!(10, 10, color: :red)
      assert %Vimage{} = Image.replace_color!(image, color: :red, replace_with: :blue)
    end

    test "replace_color!/2 raises for an invalid option" do
      assert_raise Image.Error, fn ->
        Image.replace_color!(scene(), color: :bogus_color)
      end
    end

    test "replace_color/1" do
      image = Image.open!(image_path("chroma_key/greenscreen.jpg"))
      assert {:ok, %Vimage{}} = Image.replace_color(image)
    end

    test "replace_color!/1" do
      image = Image.open!(image_path("chroma_key/greenscreen.jpg"))
      assert %Vimage{} = Image.replace_color!(image)
    end
  end

  describe "Image.feather/2" do
    test "feathers the alpha band of an image" do
      image = Image.open!(image_path("penguin_with_alpha.png"))

      assert {:ok, feathered} = Image.feather(image, sigma: 2)
      assert Image.bands(feathered) == 4
    end

    test "feathers a single band mask" do
      mask = Image.new!(50, 50, color: 255, bands: 1)

      assert {:ok, feathered} = Image.feather(mask, sigma: 2)
      assert Image.bands(feathered) == 1

      # The border is embedded and blurred so it is no longer
      # fully opaque.
      assert [edge] = Image.get_pixel!(feathered, 0, 0)
      assert edge < 255
    end

    test "returns an error when a mask is too small to feather" do
      mask = Image.new!(10, 10, color: 255, bands: 1)

      assert {:error, %Image.Error{reason: :image_too_small, value: {10, 10}, message: message}} =
               Image.feather(mask, sigma: 5)

      assert message =~ "too small to feather"
    end

    test "returns an error for a multi-band image with no alpha" do
      image = Image.new!(50, 50, color: :green)

      assert {:error, %Image.Error{reason: :no_alpha_band, message: message}} = Image.feather(image)
      assert message =~ "no alpha band"
    end

    test "feather!/2 raises for a multi-band image with no alpha" do
      image = Image.new!(50, 50, color: :green)

      assert_raise Image.Error, fn ->
        Image.feather!(image)
      end
    end

    test "feather!/2 with default options" do
      image = Image.open!(image_path("dice_transparent.png"))
      assert %Vimage{} = Image.feather!(image)
    end
  end

  describe "Image.if_then_else/4" do
    test "selects pixels from two images based on a mask" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      red = Image.new!(40, 40, color: :red)
      blue = Image.new!(40, 40, color: :blue)

      assert {:ok, selected} = Image.if_then_else(mask, red, blue)
      assert Image.get_pixel!(selected, 0, 0) == [0, 0, 255]
      assert Image.get_pixel!(selected, 20, 20) == [255, 0, 0]
    end

    test "accepts colors for the if and else branches" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      blue = Image.new!(40, 40, color: :blue)

      assert {:ok, selected} = Image.if_then_else(mask, :red, blue)
      assert Image.get_pixel!(selected, 20, 20) == [255, 0, 0]

      assert {:ok, selected} = Image.if_then_else(mask, Image.new!(40, 40, color: :red), :blue)
      assert Image.get_pixel!(selected, 0, 0) == [0, 0, 255]
    end

    test "the :blend option blends across the mask boundary" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      {:ok, feathered_mask} = Image.feather(mask, sigma: 2)
      red = Image.new!(40, 40, color: :red)
      blue = Image.new!(40, 40, color: :blue)

      assert {:ok, blended} = Image.if_then_else(feathered_mask, red, blue, blend: true)

      # At the boundary of the feathered mask the result is a
      # mix of the two images.
      [r, _g, b] = Image.get_pixel!(blended, 19, 15)
      assert r > 0 and r < 255
      assert b > 0 and b < 255
    end

    test "returns an error for an unknown color" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      assert {:error, _reason} = Image.if_then_else(mask, :bogus_color, :blue)
    end

    test "two colors with a one-band mask give an sRGB image in those colors" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      assert Image.bands(mask) == 1

      assert {:ok, selected} = Image.if_then_else(mask, :green, :white)
      assert Image.shape(selected) == {40, 40, 3}
      assert Image.colorspace(selected) == :srgb
      assert Image.get_pixel!(selected, 20, 20) == [0, 128, 0]
      assert Image.get_pixel!(selected, 0, 0) == [255, 255, 255]
    end

    test "two colors keep an alpha band when either color has one" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)

      assert {:ok, selected} = Image.if_then_else(mask, "#ff000080", 0)
      assert Image.bands(selected) == 4
      assert Image.get_pixel!(selected, 20, 20) == [255, 0, 0, 128]
      assert Image.get_pixel!(selected, 0, 0) == [0, 0, 0, 255]
    end

    test "two numbers with a one-band mask give a one-band image" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)

      assert {:ok, selected} = Image.if_then_else(mask, 255, 0)
      assert Image.bands(selected) == 1
      assert Image.get_pixel!(selected, 20, 20) == [255]
      assert Image.get_pixel!(selected, 0, 0) == [0]
    end

    test "two colors with a three-band condition are encoded for the condition" do
      condition = Image.new!(4, 4, color: :white)

      assert {:ok, selected} = Image.if_then_else(condition, :green, :white)
      assert Image.get_pixel!(selected, 0, 0) == [0, 128, 0]
    end

    test "returns an error for an unknown else color with a mask" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      assert {:error, %Image.Error{}} = Image.if_then_else(mask, :red, :bogus_color)
    end

    test "if_then_else!/4 returns an image" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      assert %Vimage{} = Image.if_then_else!(mask, :red, :blue)
    end

    test "returns an image on success" do
      condition = Image.new!(4, 4, color: [255, 255, 255])
      assert %Vimage{} = Image.if_then_else!(condition, :red, :blue)
    end

    test "raises on an invalid color" do
      condition = Image.new!(4, 4, color: [255, 255, 255])

      assert_raise Image.Error, fn ->
        Image.if_then_else!(condition, :not_a_color_name, :blue)
      end
    end

    test "returns an error, not a raise, for a branch that is neither an image nor a color" do
      condition = Image.new!(4, 4, color: 255, bands: 1)
      image = Image.new!(4, 4, color: :blue)
      tuple = {:red, opacity: 0.5}

      assert {:error,
              %Image.Error{reason: :invalid_argument, operation: :if_then_else, value: ^tuple}} =
               Image.if_then_else(condition, tuple, image)

      assert {:error, %Image.Error{reason: :invalid_argument, value: ^tuple}} =
               Image.if_then_else(condition, image, tuple)

      assert {:error, %Image.Error{reason: :invalid_argument, value: ^tuple}} =
               Image.if_then_else(condition, :red, tuple)
    end

    test "returns an error for a condition that is not an image" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :if_then_else, value: nil}} =
               Image.if_then_else(nil, :red, :blue)
    end
  end

  describe "Image.meme/3" do
    setup do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, %{image: image}}
    end

    test "generates a meme with a headline", %{image: image} do
      assert {:ok, %Vimage{} = meme} = Image.meme(image, "One Does Not Simply")
      assert Image.width(meme) == Image.width(image)
      assert Image.height(meme) == Image.height(image)
    end

    test "generates a meme with options", %{image: image} do
      assert {:ok, %Vimage{}} =
               Image.meme(image, "One Does Not Simply",
                 text: "write tests",
                 transform: :none,
                 color: :yellow,
                 outline_color: :blue,
                 weight: :normal
               )
    end

    test "returns an error for an invalid weight", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.meme(image, "HI", weight: :bogus)
    end

    test "meme!/3 returns an image", %{image: image} do
      assert %Vimage{} = Image.meme!(image, "HI")
    end

    test "meme!/3 raises for an invalid option", %{image: image} do
      assert_raise Image.Error, fn ->
        Image.meme!(image, "HI", weight: :bogus)
      end
    end
  end

  describe "Image.drop_shadow/2" do
    setup do
      %{
        cat: Image.open!(image_path("cat.png")),
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "produces a 4-band RGBA result the same size as the input", %{cat: image} do
      {:ok, shadowed} = Image.drop_shadow(image, sigma: 5.0, dy: 8)

      assert Vix.Vips.Image.bands(shadowed) == 4
      assert Image.width(shadowed) == Image.width(image)
      assert Image.height(shadowed) == Image.height(image)
    end

    test "leaves the original silhouette pixels unchanged", %{cat: image} do
      [r, g, b, a] = Image.get_pixel!(image, 270, 180)
      {:ok, shadowed} = Image.drop_shadow(image, sigma: 5.0, dy: 8)
      [r2, g2, b2, a2] = Image.get_pixel!(shadowed, 270, 180)

      assert {r, g, b, a} == {r2, g2, b2, a2}
    end

    test "adds an alpha band to images without one (rectangular silhouette)", %{hk: image} do
      refute Image.has_alpha?(image)
      {:ok, shadowed} = Image.drop_shadow(image, sigma: 4.0, dy: 6, dx: 6)
      assert Image.has_alpha?(shadowed)
    end

    test "rejects out-of-range :opacity", %{cat: image} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:opacity, 1.5}}} =
               Image.drop_shadow(image, opacity: 1.5)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:opacity, -0.1}}} =
               Image.drop_shadow(image, opacity: -0.1)
    end

    test "accepts an 8-bit or atom :opacity" do
      image = Image.new!(20, 20, color: :red)

      assert {:ok, %Vix.Vips.Image{}} = Image.drop_shadow(image, opacity: 128)
      assert {:ok, %Vix.Vips.Image{}} = Image.drop_shadow(image, opacity: :opaque)
    end

    test "returns the interpretation, band format and band count it was given" do
      base = Image.new!(40, 40, color: [10, 20, 30])

      for interpretation <- [:srgb, :rgb16, :scrgb, :lab, :lch, :cmyk, :grey16] do
        image =
          base
          |> Image.to_colorspace!(interpretation)
          |> Image.add_alpha!(0.5)

        {:ok, shadowed} = Image.drop_shadow(image, opacity: 1.0, sigma: 3)

        assert Image.colorspace(shadowed) == Image.colorspace(image),
               "#{interpretation} became #{Image.colorspace(shadowed)}"

        assert Image.band_format(shadowed) == Image.band_format(image),
               "#{interpretation} band format became #{inspect(Image.band_format(shadowed))}"

        assert Image.bands(shadowed) == Image.bands(image),
               "#{interpretation} band count became #{Image.bands(shadowed)}"
      end
    end

    test "the shadow strengthens the alpha band in proportion to its own range" do
      base = Image.new!(40, 40, color: [10, 20, 30])

      for interpretation <- [:srgb, :rgb16, :scrgb, :lab, :lch, :cmyk, :grey16] do
        image =
          base
          |> Image.to_colorspace!(interpretation)
          |> Image.add_alpha!(0.5)

        alpha_max = Image.Pixel.alpha_for!(image, :opaque)

        {:ok, shadowed} = Image.drop_shadow(image, opacity: 1.0, sigma: 3)
        {_colour, alpha} = Image.split_alpha(shadowed)

        {minimum, _} = Vix.Vips.Operation.min!(alpha)
        {maximum, _} = Vix.Vips.Operation.max!(alpha)

        # The half-transparent source stays half transparent where no
        # shadow falls, and the shadow lifts it to three quarters. Both
        # are fractions of the alpha band's own range, never of 0..255.
        assert_in_delta minimum / alpha_max,
                        0.5,
                        0.01,
                        "#{interpretation} minimum alpha was #{minimum} of #{alpha_max}"

        assert_in_delta maximum / alpha_max,
                        0.75,
                        0.01,
                        "#{interpretation} maximum alpha was #{maximum} of #{alpha_max}"
      end
    end

    test "rejects non-positive :sigma", %{cat: image} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:sigma, 0}}} =
               Image.drop_shadow(image, sigma: 0)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:sigma, -1.0}}} =
               Image.drop_shadow(image, sigma: -1.0)
    end

    test "rejects non-numeric :sigma when :dy is derived from it", %{cat: image} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:sigma, "5.0"}}} =
               Image.drop_shadow(image, sigma: "5.0")
    end
  end
end
