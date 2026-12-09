defmodule Image.AdjustmentsCoverageTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  describe "brightness/2 and brightness!/2" do
    test "increases brightness" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, brightened} = Image.brightness(image, 1.5)
      [red, green, blue] = Image.get_pixel!(brightened, 5, 5)
      assert red > 100 and green > 100 and blue > 100
    end

    test "decreases brightness" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, darkened} = Image.brightness(image, 0.5)
      [red, green, blue] = Image.get_pixel!(darkened, 5, 5)
      assert red < 100 and green < 100 and blue < 100
    end

    test "brightness of 1.0 leaves the image close to unchanged" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, adjusted} = Image.brightness(image, 1.0)
      [red, _green, _blue] = Image.get_pixel!(adjusted, 5, 5)
      assert_in_delta red, 100, 2
    end

    test "brightness!/2 returns an image" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert %Vimage{} = Image.brightness!(image, 1.5)
    end
  end

  describe "contrast/2 and contrast!/2" do
    test "increases contrast" do
      dark = Image.new!(10, 10, color: [50, 50, 50])

      assert {:ok, contrasted} = Image.contrast(dark, 1.5)
      [red, _green, _blue] = Image.get_pixel!(contrasted, 5, 5)
      # Dark tones get darker when contrast increases
      assert red < 50
    end

    test "decreases contrast" do
      dark = Image.new!(10, 10, color: [50, 50, 50])

      assert {:ok, contrasted} = Image.contrast(dark, 0.5)
      [red, _green, _blue] = Image.get_pixel!(contrasted, 5, 5)
      # Dark tones move towards the middle when contrast decreases
      assert red > 50
    end

    test "an invalid contrast value returns an error" do
      image = Image.new!(10, 10, color: :white)

      assert {:error, %Image.Error{reason: :invalid_argument, value: -1.0, message: message}} =
               Image.contrast(image, -1.0)

      assert message =~ "Invalid contrast"
    end

    test "contrast!/2 raises for an invalid contrast value" do
      image = Image.new!(10, 10, color: :white)

      assert_raise Image.Error, ~r/Invalid contrast/, fn ->
        Image.contrast!(image, -1.0)
      end
    end

    test "contrast!/2 returns an image" do
      image = Image.new!(10, 10, color: [50, 50, 50])

      assert %Vimage{} = Image.contrast!(image, 1.2)
    end
  end

  describe "saturation/2 and saturation!/2" do
    test "desaturating moves channels towards each other" do
      image = Image.new!(10, 10, color: [200, 50, 50])

      assert {:ok, desaturated} = Image.saturation(image, 0.1)
      [red, green, _blue] = Image.get_pixel!(desaturated, 5, 5)
      assert abs(red - green) < 150
    end

    test "increasing saturation preserves shape" do
      image = Image.new!(10, 10, color: [200, 50, 50])

      assert {:ok, saturated} = Image.saturation(image, 1.5)
      assert Image.shape(saturated) == {10, 10, 3}
    end

    test "saturation!/2 returns an image" do
      image = Image.new!(10, 10, color: [200, 50, 50])

      assert %Vimage{} = Image.saturation!(image, 1.5)
    end

    test "adjusts the colour of an image with an alpha band and keeps its alpha" do
      image = Image.new!(10, 10, color: [200, 50, 50, 128])

      assert {:ok, desaturated} = Image.saturation(image, 0.1)
      assert Image.shape(desaturated) == {10, 10, 4}

      [red, green, _blue, alpha] = Image.get_pixel!(desaturated, 5, 5)
      assert abs(red - green) < 150
      assert alpha == 128
    end

    test "accepts greyscale and 16-bit images with an alpha band" do
      rgba = Image.new!(10, 10, color: [200, 50, 50, 128])
      grey_alpha = Image.to_colorspace!(rgba, :bw)
      rgb16_alpha = Image.to_colorspace!(rgba, :rgb16)

      for image <- [grey_alpha, rgb16_alpha] do
        assert {:ok, saturated} = Image.saturation(image, 1.5)
        assert Image.shape(saturated) == Image.shape(image)
        assert Image.has_alpha?(saturated)
      end
    end

    test "enhance/2, which saturates, accepts an image with an alpha band" do
      image = Image.new!(10, 10, color: [200, 50, 50, 128])

      assert {:ok, enhanced} = Image.enhance(image)
      assert Image.shape(enhanced) == {10, 10, 4}
    end
  end

  describe "gamma/2 and gamma!/2" do
    setup do
      %{
        cat: Image.open!(image_path("cat.png"))
      }
    end

    test "gamma greater than 1.0 brightens midtones" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, adjusted} = Image.gamma(image, 2.2)
      [red, _green, _blue] = Image.get_pixel!(adjusted, 5, 5)
      assert red > 100
    end

    test "gamma less than 1.0 darkens midtones" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, adjusted} = Image.gamma(image, 0.5)
      [red, _green, _blue] = Image.get_pixel!(adjusted, 5, 5)
      assert red < 100
    end

    test "gamma!/2 returns an image" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert %Vimage{} = Image.gamma!(image, 2.2)
    end

    test "is a no-op at exponent 1.0", %{cat: image} do
      orig_pixel = Image.get_pixel!(image, 270, 180)
      {:ok, same} = Image.gamma(image, 1.0)
      assert Image.get_pixel!(same, 270, 180) == orig_pixel
    end

    test "exponent > 1.0 brightens the image", %{cat: image} do
      [r, _, _, _] = Image.get_pixel!(image, 270, 180)
      {:ok, brighter} = Image.gamma(image, 1.5)
      [r2, _, _, _] = Image.get_pixel!(brighter, 270, 180)
      assert r2 > r
    end

    test "exponent < 1.0 darkens the image", %{cat: image} do
      [r, _, _, _] = Image.get_pixel!(image, 270, 180)
      {:ok, darker} = Image.gamma(image, 0.6)
      [r2, _, _, _] = Image.get_pixel!(darker, 270, 180)
      assert r2 < r
    end

    test "returns an error for non-positive exponents", %{cat: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: +0.0}} =
               Image.gamma(image, 0.0)

      assert {:error, %Image.Error{reason: :invalid_argument, value: -0.5}} =
               Image.gamma(image, -0.5)
    end

    test "returns an error for an exponent of the wrong type", %{cat: image} do
      for exponent <- [nil, "", :"", :bad, [1], %{}] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^exponent}} =
                 Image.gamma(image, exponent),
               "#{inspect(exponent)} was not rejected"
      end
    end

    test "gamma!/2 raises Image.Error, not FunctionClauseError", %{cat: image} do
      assert_raise Image.Error, fn -> Image.gamma!(image, 0.0) end
    end

    test "gamma! raises only on invalid input", %{cat: image} do
      assert %Vix.Vips.Image{} = Image.gamma!(image, 1.4)
    end
  end

  describe "sepia/2 and sepia!/2" do
    setup do
      %{
        cat: Image.open!(image_path("cat.png")),
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "applies a sepia tone at full strength" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, sepia} = Image.sepia(image)
      [red, green, blue] = Image.get_pixel!(sepia, 5, 5)
      # Sepia gives warm tones: red >= green >= blue
      assert red >= green
      assert green >= blue
    end

    test "applies a partial-strength sepia tone" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, sepia} = Image.sepia(image, 0.5)
      assert Image.shape(sepia) == {10, 10, 3}
    end

    test "sepia!/2 returns an image" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert %Vimage{} = Image.sepia!(image)
    end

    test "strength 0.0 is the identity", %{cat: image} do
      pixel = Image.get_pixel!(image, 270, 180)
      {:ok, none} = Image.sepia(image, 0.0)
      [r1, g1, b1, _] = pixel
      [r2, g2, b2, _] = Image.get_pixel!(none, 270, 180)
      assert_in_delta r1, r2, 0.5
      assert_in_delta g1, g2, 0.5
      assert_in_delta b1, b2, 0.5
    end

    test "strength 1.0 produces classic sepia (red >= green >= blue)", %{cat: image} do
      {:ok, full} = Image.sepia(image)
      [r, g, b | _] = Image.get_pixel!(full, 270, 180)
      assert r >= g
      assert g >= b
    end

    test "intermediate strengths blend toward sepia", %{cat: image} do
      [r0, g0, b0 | _] = Image.get_pixel!(image, 270, 180)
      {:ok, half} = Image.sepia(image, 0.5)
      [r, g, b | _] = Image.get_pixel!(half, 270, 180)

      # The blended pixel sits between original and full sepia
      # along each channel.
      {:ok, full} = Image.sepia(image, 1.0)
      [rf, gf, bf | _] = Image.get_pixel!(full, 270, 180)

      assert (r >= min(r0, rf) and r <= max(r0, rf)) or abs(r - (r0 + rf) / 2) < 5
      assert (g >= min(g0, gf) and g <= max(g0, gf)) or abs(g - (g0 + gf) / 2) < 5
      assert (b >= min(b0, bf) and b <= max(b0, bf)) or abs(b - (b0 + bf) / 2) < 5
    end

    test "tones an image in any colour space as it tones sRGB", %{hk: image} do
      [r, g, b] = image |> Image.sepia!() |> Image.get_pixel!(500, 300)

      for colorspace <- [:rgb16, :scrgb, :lab, :lch, :hsv, :xyz, :oklab, :oklch, :cmyk] do
        converted = Image.to_colorspace!(image, colorspace)
        assert {:ok, toned} = Image.sepia(converted)
        assert Image.colorspace(toned) == colorspace

        [r2, g2, b2] =
          toned
          |> Image.to_colorspace!(:srgb)
          |> Image.get_pixel!(500, 300)

        # CMYK goes through an ICC profile each way, so it is looser.
        delta =
          if colorspace == :cmyk do
            12
          else
            3
          end

        assert_in_delta r, r2, delta, "#{colorspace}: red"
        assert_in_delta g, g2, delta, "#{colorspace}: green"
        assert_in_delta b, b2, delta, "#{colorspace}: blue"
      end
    end

    test "returns a greyscale image in its own colour space", %{hk: image} do
      for grey <- [:bw, :grey16] do
        converted = Image.to_colorspace!(image, grey)

        assert {:ok, toned} = Image.sepia(converted)
        assert Image.colorspace(toned) == grey
        assert Image.shape(toned) == Image.shape(converted)
      end
    end

    test "keeps the alpha band of a greyscale image" do
      image =
        Image.new!(10, 10, color: [200, 150, 100, 200])
        |> Image.to_colorspace!(:bw)

      assert {:ok, toned} = Image.sepia(image)
      assert Image.shape(toned) == {10, 10, 2}
      assert [_, 200] = Image.get_pixel!(toned, 5, 5)
    end

    test "tones a one-band image labelled sRGB" do
      # A one-band image labelled sRGB (Image.new/3 labels it greyscale
      # unless told otherwise) is converted to three-band sRGB and toned.
      image = Image.new!(10, 10, color: 128, bands: 1, colorspace: :srgb)

      assert {:ok, toned} = Image.sepia(image)
      assert [red, green, blue] = Image.get_pixel!(toned, 5, 5)
      assert red > green and green > blue
    end

    test "returns an error for out-of-range strengths", %{cat: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 1.5}} =
               Image.sepia(image, 1.5)

      assert {:error, %Image.Error{reason: :invalid_argument, value: -0.1}} =
               Image.sepia(image, -0.1)
    end

    test "returns an error for a strength of the wrong type", %{cat: image} do
      for strength <- [nil, "", :"", :bad, [1], %{}] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^strength}} =
                 Image.sepia(image, strength),
               "#{inspect(strength)} was not rejected"
      end
    end

    test "sepia!/2 raises Image.Error, not FunctionClauseError", %{cat: image} do
      assert_raise Image.Error, fn -> Image.sepia!(image, 1.5) end
    end
  end

  describe "invert/1 and invert!/1" do
    test "inverts pixel values" do
      image = Image.new!(10, 10, color: [10, 100, 200])

      assert {:ok, inverted} = Image.invert(image)
      assert Image.get_pixel!(inverted, 5, 5) == [245, 155, 55]
    end

    test "inverting twice returns the original values" do
      image = Image.new!(10, 10, color: [10, 100, 200])

      {:ok, inverted} = Image.invert(image)
      {:ok, restored} = Image.invert(inverted)

      assert Image.get_pixel!(restored, 5, 5) == [10, 100, 200]
    end

    test "invert!/1 returns an image" do
      image = Image.new!(10, 10, color: [10, 100, 200])

      assert %Vimage{} = Image.invert!(image)
    end
  end

  describe "equalize/2 and equalize!/2" do
    test "equalizes all bands" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, equalized} = Image.equalize(image, :all)
      assert Image.shape(equalized) == Image.shape(image)
    end

    test "equalizes the luminance band" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, equalized} = Image.equalize(image, :luminance)
      assert Image.shape(equalized) == Image.shape(image)
      assert Image.colorspace(equalized) == Image.colorspace(image)
    end

    test "default is :all" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, %Vimage{}} = Image.equalize(image)
    end

    test "returns an error for invalid bands" do
      image = Image.new!(10, 10, color: :white)

      assert {:error, %Image.Error{reason: :invalid_argument, value: :invalid, message: message}} =
               Image.equalize(image, :invalid)

      assert message =~ "Invalid bands parameter"
    end

    test "equalize!/2 returns an image" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert %Vimage{} = Image.equalize!(image, :all)
    end

    test "equalize!/2 raises for invalid bands" do
      image = Image.new!(10, 10, color: :white)

      # Constructed at runtime so the compiler's type checker does not
      # flag the deliberately invalid bands argument.
      invalid_bands = String.to_atom("invalid")

      assert_raise Image.Error, fn ->
        Image.equalize!(image, invalid_bands)
      end
    end
  end

  describe "to_colorspace/2 and to_colorspace!/2" do
    setup do
      {:ok, image: Image.new!(10, 10, color: [200, 50, 50])}
    end

    test "converts to :lab and back to :srgb", %{image: image} do
      assert {:ok, lab} = Image.to_colorspace(image, :lab)
      assert Image.colorspace(lab) == :lab

      assert {:ok, srgb} = Image.to_colorspace(lab, :srgb)
      assert Image.colorspace(srgb) == :srgb

      [red, green, blue] = Image.get_pixel!(srgb, 5, 5)
      assert_in_delta red, 200, 2
      assert_in_delta green, 50, 2
      assert_in_delta blue, 50, 2
    end

    test "converts to :lch", %{image: image} do
      assert {:ok, lch} = Image.to_colorspace(image, :lch)
      assert Image.colorspace(lch) == :lch
    end

    test "converts to :labs", %{image: image} do
      assert {:ok, labs} = Image.to_colorspace(image, :labs)
      assert Image.colorspace(labs) == :labs
    end

    test "converts to :scrgb", %{image: image} do
      assert {:ok, scrgb} = Image.to_colorspace(image, :scrgb)
      assert Image.colorspace(scrgb) == :scrgb
      assert {:f, _} = Image.band_format(scrgb)
    end

    test "converts to :rgb16", %{image: image} do
      assert {:ok, rgb16} = Image.to_colorspace(image, :rgb16)
      assert Image.colorspace(rgb16) == :rgb16
      assert Image.band_format(rgb16) == {:u, 16}
    end

    test "converts to :cmyk", %{image: image} do
      assert {:ok, cmyk} = Image.to_colorspace(image, :cmyk)
      assert Image.colorspace(cmyk) == :cmyk
      assert Image.bands(cmyk) == 4
    end

    test "converts to :bw", %{image: image} do
      assert {:ok, bw} = Image.to_colorspace(image, :bw)
      assert Image.colorspace(bw) == :bw
      assert Image.bands(bw) == 1
    end

    test "returns an error for an unknown colorspace", %{image: image} do
      assert {:error,
              %Image.Error{
                reason: :unknown_interpretation,
                value: :not_a_colorspace,
                message: message
              }} = Image.to_colorspace(image, :not_a_colorspace)

      assert message =~ "Unknown interpretation"
    end

    test "to_colorspace!/2 returns an image", %{image: image} do
      bw = Image.to_colorspace!(image, :bw)
      assert Image.colorspace(bw) == :bw
    end

    test "to_colorspace!/2 raises for an unknown colorspace", %{image: image} do
      assert_raise Image.Error, fn ->
        Image.to_colorspace!(image, :not_a_colorspace)
      end
    end
  end

  describe "add_alpha/2 and add_alpha!/2" do
    test "adds an opaque alpha band" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, with_alpha} = Image.add_alpha(image, :opaque)
      assert Image.bands(with_alpha) == 4
      assert Image.get_pixel!(with_alpha, 5, 5) == [10, 20, 30, 255]
    end

    test "adds a transparent alpha band" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, with_alpha} = Image.add_alpha(image, :transparent)
      assert Image.get_pixel!(with_alpha, 5, 5) == [10, 20, 30, 0]
    end

    test "adds an alpha band with an integer opacity" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, with_alpha} = Image.add_alpha(image, 128)
      assert Image.get_pixel!(with_alpha, 5, 5) == [10, 20, 30, 128]
    end

    test "scales an integer opacity to a 16-bit alpha band" do
      image = Image.to_colorspace!(Image.new!(10, 10, color: [10, 20, 30]), :rgb16)

      assert {:ok, with_alpha} = Image.add_alpha(image, 128)
      assert List.last(Image.get_pixel!(with_alpha, 5, 5)) == 32_896
    end

    test "scales an integer opacity to an scRGB alpha band" do
      image = Image.to_colorspace!(Image.new!(10, 10, color: [10, 20, 30]), :scrgb)

      assert {:ok, with_alpha} = Image.add_alpha(image, 128)
      assert_in_delta List.last(Image.get_pixel!(with_alpha, 5, 5)), 0.50196, 1.0e-5
    end

    test "an opaque alpha band is fully opaque in every interpretation" do
      for {colorspace, opaque} <- [srgb: 255, rgb16: 65_535, grey16: 65_535, scrgb: 1.0] do
        image = Image.to_colorspace!(Image.new!(10, 10, color: [10, 20, 30]), colorspace)

        assert {:ok, with_alpha} = Image.add_alpha(image, :opaque)

        assert List.last(Image.get_pixel!(with_alpha, 5, 5)) == opaque,
               "#{colorspace} opaque alpha was #{List.last(Image.get_pixel!(with_alpha, 5, 5))}"
      end
    end

    test "adds an alpha band with a float opacity" do
      for {colorspace, half} <- [srgb: 128, rgb16: 32_768, scrgb: 0.5] do
        image = Image.to_colorspace!(Image.new!(10, 10, color: [10, 20, 30]), colorspace)

        assert {:ok, with_alpha} = Image.add_alpha(image, 0.5)

        assert List.last(Image.get_pixel!(with_alpha, 5, 5)) == half,
               "#{colorspace} half alpha was #{List.last(Image.get_pixel!(with_alpha, 5, 5))}"
      end
    end

    test "adds an alpha band from a single-band image" do
      image = Image.new!(10, 10, color: [10, 20, 30])
      alpha = Image.new!(10, 10, color: 200, bands: 1)

      assert {:ok, with_alpha} = Image.add_alpha(image, alpha)
      assert Image.get_pixel!(with_alpha, 5, 5) == [10, 20, 30, 200]
    end

    test "returns an error when the image already has an alpha band" do
      image = Image.new!(10, 10, color: [10, 20, 30])
      {:ok, with_alpha} = Image.add_alpha(image, :opaque)

      assert {:error, %Image.Error{reason: :has_alpha_band, message: message}} =
               Image.add_alpha(with_alpha, :opaque)

      assert message =~ "already has an alpha band"
    end

    test "returns an error when the alpha image has more than one band" do
      image = Image.new!(10, 10, color: [10, 20, 30])
      not_alpha = Image.new!(10, 10, color: [1, 2, 3])

      assert {:error, %Image.Error{reason: :wrong_band_count, value: 3, message: message}} =
               Image.add_alpha(image, not_alpha)

      assert message =~ "more than one band"
    end

    test "add_alpha!/2 returns an image" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      with_alpha = Image.add_alpha!(image, :opaque)
      assert Image.bands(with_alpha) == 4
    end

    test "add_alpha!/2 raises when the image already has an alpha band" do
      image = Image.new!(10, 10, color: [10, 20, 30])
      with_alpha = Image.add_alpha!(image, :opaque)

      assert_raise Image.Error, fn ->
        Image.add_alpha!(with_alpha, :opaque)
      end
    end
  end

  describe "split_alpha/1" do
    test "splits the alpha band from an image with alpha" do
      image = Image.new!(10, 10, color: [10, 20, 30])
      with_alpha = Image.add_alpha!(image, 128)

      {bands, alpha} = Image.split_alpha(with_alpha)

      assert Image.bands(bands) == 3
      assert Image.bands(alpha) == 1
      assert Image.get_pixel!(alpha, 5, 5) == [128]
    end

    test "returns nil alpha for an image without alpha" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      {bands, alpha} = Image.split_alpha(image)

      assert Image.bands(bands) == 3
      assert alpha == nil
    end
  end

  describe "flatten/2 and flatten!/2" do
    test "flattens an alpha band onto the default black background" do
      image = Image.new!(10, 10, color: [200, 100, 50])
      transparent = Image.add_alpha!(image, :transparent)

      assert {:ok, flattened} = Image.flatten(transparent)
      assert Image.bands(flattened) == 3
      refute Image.has_alpha?(flattened)
      assert Image.get_pixel!(flattened, 5, 5) == [0, 0, 0]
    end

    test "flattens onto a background color" do
      image = Image.new!(10, 10, color: [200, 100, 50])
      transparent = Image.add_alpha!(image, :transparent)

      assert {:ok, flattened} = Image.flatten(transparent, background: :white)
      assert Image.get_pixel!(flattened, 5, 5) == [255, 255, 255]
    end

    test "an image without alpha is returned unchanged" do
      image = Image.new!(10, 10, color: [200, 100, 50])

      assert {:ok, flattened} = Image.flatten(image)
      assert Image.get_pixel!(flattened, 5, 5) == [200, 100, 50]
    end

    test "a nil background falls back to the colorspace-native default (black for sRGB)" do
      image = Image.new!(10, 10, color: [200, 100, 50])
      transparent = Image.add_alpha!(image, :transparent)

      assert {:ok, flattened} = Image.flatten(transparent, background: nil)
      assert Image.get_pixel!(flattened, 5, 5) == [0, 0, 0]
    end

    test "flatten!/2 returns an image" do
      image = Image.new!(10, 10, color: [200, 100, 50])
      transparent = Image.add_alpha!(image, :transparent)

      flattened = Image.flatten!(transparent)
      refute Image.has_alpha?(flattened)
    end

    test "the default flattens onto the colorspace-native background (paper-white for CMYK)" do
      base = Image.new!(8, 8, color: [200, 100, 50]) |> Image.to_colorspace!(:cmyk)
      {:ok, transparent} = Image.add_alpha(base, :transparent)
      {:ok, cmyk} = Image.Draw.rect(transparent, 0, 0, 3, 3, color: [255, 0, 0, 255, 255])

      {:ok, flattened} = Image.flatten(cmyk)
      # CMYK's native empty is no-ink / paper-white, not full-K black.
      assert Image.get_pixel!(flattened, 6, 6) == [0, 0, 0, 0]
    end

    test "an explicit :black forces full-K black even on CMYK" do
      base = Image.new!(8, 8, color: [200, 100, 50]) |> Image.to_colorspace!(:cmyk)
      {:ok, transparent} = Image.add_alpha(base, :transparent)
      {:ok, cmyk} = Image.Draw.rect(transparent, 0, 0, 3, 3, color: [255, 0, 0, 255, 255])

      {:ok, flattened} = Image.flatten(cmyk, background: :black)
      assert Image.get_pixel!(flattened, 6, 6) == [0, 0, 0, 255]
    end
  end

  describe "multiply_alpha/2 and multiply_alpha!/2" do
    setup do
      %{
        cat: Image.open!(image_path("cat.png"))
      }
    end

    test "scales the alpha band by the factor" do
      image = Image.new!(10, 10, color: [10, 20, 30])
      opaque = Image.add_alpha!(image, :opaque)

      assert {:ok, translucent} = Image.multiply_alpha(opaque, 0.5)
      [_red, _green, _blue, alpha] = Image.get_pixel!(translucent, 5, 5)
      assert_in_delta alpha, 128, 1
    end

    test "adds an alpha band to an image without one" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, translucent} = Image.multiply_alpha(image, 0.25)
      assert Image.bands(translucent) == 4
      [_red, _green, _blue, alpha] = Image.get_pixel!(translucent, 5, 5)
      assert_in_delta alpha, 64, 1
    end

    test "a factor of 0.0 makes the image fully transparent" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, transparent} = Image.multiply_alpha(image, 0.0)
      [_red, _green, _blue, alpha] = Image.get_pixel!(transparent, 5, 5)
      assert alpha == 0
    end

    test "multiply_alpha!/2 returns an image" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert %Vimage{} = Image.multiply_alpha!(image, 0.5)
    end

    test "halves the alpha band at factor 0.5", %{cat: image} do
      [_, _, _, a0] = Image.get_pixel!(image, 270, 180)
      {:ok, half} = Image.multiply_alpha(image, 0.5)
      [_, _, _, a] = Image.get_pixel!(half, 270, 180)
      assert_in_delta a, a0 * 0.5, 1.0
    end

    test "returns an error for factors outside [0, 1]", %{cat: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 1.5}} =
               Image.multiply_alpha(image, 1.5)

      assert {:error, %Image.Error{reason: :invalid_argument, value: -0.5}} =
               Image.multiply_alpha(image, -0.5)
    end

    test "returns an error for any non-numeric factor", %{cat: image} do
      for factor <- [nil, "", :"", :opaque, "0.5", [0.5], %{}, {0.5}] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^factor}} =
                 Image.multiply_alpha(image, factor),
               "#{inspect(factor)} was not rejected"
      end
    end

    test "multiply_alpha!/2 raises Image.Error, not FunctionClauseError", %{cat: image} do
      assert_raise Image.Error, fn -> Image.multiply_alpha!(image, 1.5) end
      assert_raise Image.Error, fn -> Image.multiply_alpha!(image, -0.5) end
    end

    test "scales the alpha band to the interpretation, not to 8 bits" do
      base = Image.new!(20, 20, color: [10, 20, 30])

      for interpretation <- [:srgb, :rgb16, :scrgb, :lab] do
        image = Image.to_colorspace!(base, interpretation)
        alpha_max = Image.Pixel.alpha_for!(image, :opaque)

        {:ok, half} = Image.multiply_alpha(image, 0.5)
        [_, _, _, alpha] = Image.get_pixel!(half, 10, 10)

        # Half opacity is half of the alpha band's own range, whether
        # that range is 0..255, 0..65_535 or 0.0..1.0.
        assert_in_delta alpha / alpha_max,
                        0.5,
                        0.01,
                        "#{interpretation} alpha was #{alpha} of #{alpha_max}"

        assert Image.band_format(half) == Image.band_format(image)
      end
    end
  end

  describe "sharpen/2 and sharpen!/2" do
    test "sharpens an image" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, sharpened} = Image.sharpen(image)
      assert Image.shape(sharpened) == Image.shape(image)
    end

    test "sharpens with a sigma option" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, %Vimage{}} = Image.sharpen(image, sigma: 2.0)
    end

    test "returns an error for an invalid option" do
      image = Image.new!(10, 10, color: :white)

      assert {:error, %Image.Error{}} = Image.sharpen(image, sigma: :invalid)
    end

    test "sharpen!/2 returns an image" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert %Vimage{} = Image.sharpen!(image)
    end

    test "sharpen!/2 raises for an invalid option" do
      image = Image.new!(10, 10, color: :white)

      assert_raise Image.Error, fn ->
        Image.sharpen!(image, sigma: :invalid)
      end
    end
  end

  describe "cast/2 and cast!/2" do
    test "casts to another band format and back" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, wider} = Image.cast(image, {:u, 16})
      assert Image.band_format(wider) == {:u, 16}

      assert {:ok, restored} = Image.cast(wider, {:u, 8})
      assert Image.band_format(restored) == {:u, 8}
      assert Image.get_pixel!(restored, 5, 5) == [10, 20, 30]
    end

    test "returns an error for an unknown band format" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:error, %Image.Error{}} = Image.cast(image, {:u, 3})
    end

    test "cast!/2 returns an image" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert %Vimage{} = Image.cast!(image, {:f, 32})
    end

    test "cast!/2 raises for an unknown band format" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert_raise Image.Error, fn ->
        Image.cast!(image, {:u, 3})
      end
    end
  end

  describe "posterize/2 and posterize!/2" do
    setup do
      %{
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "with 2 levels produces only 2 distinct values per band", %{hk: image} do
      {:ok, p2} = Image.posterize(image, 2)

      values =
        for x <- 0..(Image.width(image) - 1)//200,
            y <- 0..(Image.height(image) - 1)//200,
            do: Image.get_pixel!(p2, x, y)

      r_values = values |> Enum.map(&hd/1) |> Enum.uniq()
      assert length(r_values) <= 2
    end

    test "with 256 levels is effectively a no-op", %{hk: image} do
      orig = Image.get_pixel!(image, 100, 100)
      {:ok, p} = Image.posterize(image, 256)
      assert Image.get_pixel!(p, 100, 100) == orig
    end

    test "returns an error for out-of-range levels", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 1}} =
               Image.posterize(image, 1)

      assert {:error, %Image.Error{reason: :invalid_argument, value: 257}} =
               Image.posterize(image, 257)
    end

    test "returns an error for levels of the wrong type", %{hk: image} do
      for levels <- [nil, "", :"", :bad, [1], %{}] ++ [2.5] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^levels}} =
                 Image.posterize(image, levels),
               "#{inspect(levels)} was not rejected"
      end
    end

    test "posterize!/2 raises Image.Error, not FunctionClauseError", %{hk: image} do
      assert_raise Image.Error, fn -> Image.posterize!(image, 1) end
    end
  end

  describe "apply_tone_curve/2 and apply_tone_curve!/2" do
    setup do
      image =
        "./test/support/images/Hong-Kong-2015-07-1998.jpg"
        |> Image.open!()
        |> Image.thumbnail!(300)

      {:ok, image: image, options: [shadows: 20, highlights: -15]}
    end

    test "curves an image in any colour space as it curves sRGB", %{image: image, options: options} do
      reference = Image.apply_tone_curve!(image, options)

      for colorspace <- [:rgb16, :hsv, :lab, :lch, :scrgb, :xyz, :oklab, :labs, :cmyk] do
        converted = Image.to_colorspace!(image, colorspace)

        assert {:ok, %Vimage{} = curved} = Image.apply_tone_curve(converted, options)
        assert Image.colorspace(curved) == colorspace
        assert Image.band_format(curved) == Image.band_format(converted)

        {:ok, difference} =
          curved
          |> Image.to_colorspace!(:srgb)
          |> Image.Math.subtract!(reference)
          |> Image.Math.abs()

        # CMYK goes through an ICC profile each way, which alone moves
        # sRGB by about eight levels.
        limit =
          if colorspace == :cmyk do
            12.0
          else
            1.5
          end

        assert Vix.Vips.Operation.avg!(difference) < limit, "#{colorspace}"
      end
    end

    test "curves a greyscale image in its own colour space", %{image: image, options: options} do
      for grey <- [:bw, :grey16] do
        converted = Image.to_colorspace!(image, grey)

        assert {:ok, curved} = Image.apply_tone_curve(converted, options)
        assert Image.colorspace(curved) == grey
        assert Image.shape(curved) == Image.shape(converted)
        refute Image.get_pixel!(curved, 150, 100) == Image.get_pixel!(converted, 150, 100)
      end
    end

    test "keeps the alpha band of an image in another colour space", %{
      image: image,
      options: options
    } do
      lab = image |> Image.add_alpha!(100) |> Image.to_colorspace!(:lab)

      assert {:ok, curved} = Image.apply_tone_curve(lab, options)
      assert Image.bands(curved) == 4
      assert_in_delta List.last(Image.get_pixel!(curved, 5, 5)), 100, 0.01
    end

    test "returns an invalid option error for an image in another colour space", %{image: image} do
      lab = Image.to_colorspace!(image, :lab)

      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.apply_tone_curve(lab, shadows: 99)
    end
  end

  describe "local_contrast/2 and local_contrast!/2" do
    setup do
      {:ok, image: Image.open!("./test/support/images/Kip_small.jpg")}
    end

    test "adjusts an image in any colour space and band format", %{image: image} do
      reference = Image.local_contrast!(image, window_size: 31)

      for colorspace <- [:rgb16, :scrgb, :lab, :lch, :hsv, :oklab, :cmyk, :bw, :grey16] do
        converted = Image.to_colorspace!(image, colorspace)

        assert {:ok, %Vimage{} = adjusted} = Image.local_contrast(converted, window_size: 31)
        assert Image.colorspace(adjusted) == colorspace
        assert Image.band_format(adjusted) == Image.band_format(converted)
        assert Image.shape(adjusted) == Image.shape(converted)

        # Lightness is equalized the same way whatever the colour space,
        # within the differences of libvips' own conversions to Lab.
        unless colorspace == :cmyk do
          {:ok, difference} =
            adjusted
            |> Image.to_colorspace!(:srgb)
            |> Image.Math.subtract!(reference)
            |> Image.Math.abs()

          assert Vix.Vips.Operation.avg!(difference) < 3.0, "#{colorspace}"
        end
      end
    end

    test "keeps the alpha band unchanged", %{image: image} do
      {width, height, _bands} = Image.shape(image)

      alpha =
        Vix.Vips.Operation.xyz!(width, height)[0]
        |> Image.Math.divide!(width / 255)
        |> Image.cast!({:u, 8})

      with_alpha = Image.add_alpha!(image, alpha)

      assert {:ok, adjusted} = Image.local_contrast(with_alpha, window_size: 31)
      assert Image.bands(adjusted) == 4

      {:ok, difference} =
        with_alpha[3]
        |> Image.Math.subtract!(adjusted[3])
        |> Image.Math.abs()

      {maximum, _positions} = Vix.Vips.Operation.max!(difference)
      assert maximum == 0.0
    end

    test "adjusts lightness without shifting colour towards grey" do
      {:ok, noise} = Vix.Vips.Operation.gaussnoise(64, 64, sigma: 20.0, mean: 0.0)

      image =
        Image.new!(64, 64, color: [120, 100, 80])
        |> Image.Math.add!(noise)
        |> Image.cast!({:u, 8})

      assert {:ok, adjusted} = Image.local_contrast(image, window_size: 15)
      assert [red, green, blue] = Image.average!(adjusted)
      assert red - green > 15 and green - blue > 15
    end
  end

  describe "tint/2 and tint!/2" do
    setup do
      %{
        cat: Image.open!(image_path("cat.png")),
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "produces a tinted monochrome — no green when blue tint is applied", %{hk: image} do
      {:ok, blue} = Image.tint(image, "#0080ff")

      [r, _g, _b | _] = Image.get_pixel!(blue, 100, 100)
      # The red channel of the tint colour is 0, so every output
      # pixel's red channel must be 0 (within float rounding).
      assert_in_delta r, 0.0, 0.5
    end

    test "channel proportions follow the tint colour", %{hk: image} do
      {:ok, gold} = Image.tint(image, "#a08020")

      [r, g, b | _] = Image.get_pixel!(gold, 100, 100)
      # Gold is #a08020 → r:160 g:128 b:32. The output ratios
      # should approximate r:g:b = 160:128:32 (5:4:1).
      assert r > g
      assert g > b
    end

    test "preserves alpha bands", %{cat: image} do
      assert Image.has_alpha?(image)
      {:ok, tinted} = Image.tint(image, "#a08020")
      assert Image.has_alpha?(tinted)
    end

    test "tint! raises only on invalid input", %{hk: image} do
      assert %Vix.Vips.Image{} = Image.tint!(image, "#a08020")

      assert_raise Image.Error, fn -> Image.tint!(image, "not a colour") end
    end

    test "tints an image in any colour space as it tints sRGB", %{hk: image} do
      [r, g, b] = image |> Image.tint!(:orange) |> Image.get_pixel!(500, 300)

      for colorspace <- [:rgb16, :scrgb, :lab, :lch, :hsv, :xyz, :oklab, :oklch, :cmyk] do
        converted = Image.to_colorspace!(image, colorspace)
        assert {:ok, %Vimage{} = tinted} = Image.tint(converted, :orange)
        assert Image.colorspace(tinted) == colorspace

        [r2, g2, b2] =
          tinted
          |> Image.to_colorspace!(:srgb)
          |> Image.get_pixel!(500, 300)

        # CMYK goes through an ICC profile each way, which lifts the
        # zero blue channel, so it is checked for the tint's order only.
        if colorspace == :cmyk do
          assert r2 > g2 and g2 > b2
        else
          assert_in_delta r, r2, 3, "#{colorspace}: red"
          assert_in_delta g, g2, 3, "#{colorspace}: green"
          assert_in_delta b, b2, 3, "#{colorspace}: blue"
        end
      end
    end

    test "returns a greyscale image as an image in its own colour space", %{hk: image} do
      for grey <- [:bw, :grey16] do
        converted = Image.to_colorspace!(image, grey)

        assert {:ok, %Vimage{} = tinted} = Image.tint(converted, :orange)
        assert Image.colorspace(tinted) == grey
        assert Image.shape(tinted) == Image.shape(converted)
      end
    end

    test "keeps the alpha band of a greyscale image" do
      image =
        Image.new!(10, 10, color: [200, 150, 100, 200])
        |> Image.to_colorspace!(:bw)

      assert {:ok, tinted} = Image.tint(image, :orange)
      assert Image.shape(tinted) == {10, 10, 2}
      assert [_, 200] = Image.get_pixel!(tinted, 5, 5)
    end

    test "tints a one-band image labelled sRGB" do
      # A one-band image labelled sRGB (Image.new/3 labels it greyscale
      # unless told otherwise) is converted to three-band sRGB and tinted.
      image = Image.new!(10, 10, color: 128, bands: 1, colorspace: :srgb)

      assert {:ok, tinted} = Image.tint(image, :orange)
      assert [red, green, blue] = Image.get_pixel!(tinted, 5, 5)
      assert red > green and green > blue
    end

    test "returns an invalid colour error naming the operation", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_color, operation: :tint}} =
               Image.tint(image, "no-such-colour")
    end
  end

  describe "fade/2 and fade!/2" do
    setup do
      %{
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "default :bottom fade leaves the top opaque and the bottom transparent", %{hk: image} do
      {:ok, faded} = Image.fade(image, length: 0.2)
      h = Image.height(image)

      [_, _, _, a_top] = Image.get_pixel!(faded, 100, 10)
      [_, _, _, a_bot] = Image.get_pixel!(faded, 100, h - 10)

      assert a_top == 255
      assert a_bot < 10
    end

    test ":all edges produces transparent corners and opaque centre", %{hk: image} do
      {:ok, faded} = Image.fade(image, edges: :all, length: 0.1)
      w = Image.width(image)
      h = Image.height(image)

      [_, _, _, a_corner] = Image.get_pixel!(faded, 5, 5)
      [_, _, _, a_centre] = Image.get_pixel!(faded, div(w, 2), div(h, 2))

      assert a_corner < 10
      assert a_centre == 255
    end

    test ":length accepts both float fractions and integer pixels", %{hk: image} do
      {:ok, frac} = Image.fade(image, edges: :bottom, length: 0.2)
      {:ok, px} = Image.fade(image, edges: :bottom, length: round(Image.height(image) * 0.2))

      h = Image.height(image)
      [_, _, _, a_frac] = Image.get_pixel!(frac, 100, h - 10)
      [_, _, _, a_px] = Image.get_pixel!(px, 100, h - 10)

      # Both representations of "20% of height" should land within
      # one pixel of each other after the gradient is rasterised.
      assert_in_delta a_frac, a_px, 5
    end

    test "adds an alpha band to images without one, then fades", %{hk: image} do
      refute Image.has_alpha?(image)
      {:ok, faded} = Image.fade(image, edges: :bottom, length: 0.2)
      assert Image.has_alpha?(faded)
    end

    test "rejects unknown edge atoms", %{hk: image} do
      assert {:error, %Image.Error{}} = Image.fade(image, edges: :diagonal)
    end

    test "rejects mixed valid + invalid edges", %{hk: image} do
      assert {:error, %Image.Error{}} = Image.fade(image, edges: [:top, :diagonal])
    end

    test "the gradient scales to the interpretation, not to 8 bits" do
      base = Image.new!(20, 20, color: [10, 20, 30])

      # The fade profile as a fraction of full opacity, sampled down the
      # faded edge. It is a property of the gradient, so it must be the
      # same for every interpretation.
      profile = [{5, 1.0}, {12, 0.749}, {15, 0.451}, {19, 0.051}]

      for interpretation <- [:srgb, :rgb16, :scrgb] do
        image = Image.to_colorspace!(base, interpretation)
        alpha_max = Image.Pixel.alpha_for!(image, :opaque)

        {:ok, faded} = Image.fade(image, edges: :bottom, length: 10)

        for {y, fraction} <- profile do
          alpha = faded |> Image.get_pixel!(10, y) |> List.last()

          assert_in_delta alpha / alpha_max,
                          fraction,
                          0.01,
                          "#{interpretation} alpha at y=#{y} was #{alpha} of #{alpha_max}"
        end
      end
    end
  end

  describe "blur/2 and blur!/2" do
    test "blur!/2 with default options" do
      image = Image.new!(8, 8, color: :red)
      assert %Vimage{} = Image.blur!(image)
    end
  end
end
