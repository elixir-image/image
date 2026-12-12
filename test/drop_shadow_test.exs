defmodule Image.DropShadowTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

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
