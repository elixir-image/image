defmodule Image.SepiaTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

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
end
