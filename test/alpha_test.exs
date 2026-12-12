defmodule Image.AlphaTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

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

  describe "has_alpha?/1 and alpha_band/1" do
    test "false and nil for an image without alpha" do
      image = Image.new!(10, 10, color: :white)

      refute Image.has_alpha?(image)
      assert Image.alpha_band(image) == nil
    end

    test "true and band index for an image with alpha" do
      image = Image.open!(image_path("penguin_with_alpha.png"))

      assert Image.has_alpha?(image)
      assert Image.alpha_band(image) == 3
    end

    test "alpha added with add_alpha/2 is detected" do
      image = Image.new!(10, 10, color: :white)
      {:ok, with_alpha} = Image.add_alpha(image, :opaque)

      assert Image.has_alpha?(with_alpha)
      assert Image.alpha_band(with_alpha) == 3
    end
  end
end
