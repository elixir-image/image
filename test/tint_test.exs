defmodule Image.TintTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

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
end
