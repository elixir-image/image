defmodule Image.GroupA.Test do
  @moduledoc """
  Tests for the Group-A `image_plug`-driven additions:
  `Image.gamma/2`, `Image.sepia/2`, `Image.posterize/2`,
  `Image.multiply_alpha/2`, `Image.set_orientation/2`, and the
  `:lossy` / `:chroma_subsampling` write options.

  Also covers the `add_alpha/2` constant fix where `:opaque`
  used to write an alpha=0 band.
  """
  use ExUnit.Case, async: true
  import Image.TestSupport

  setup do
    %{
      cat: Image.open!(image_path("cat.png")),
      hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
    }
  end

  describe "Image.gamma/2" do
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

  describe "Image.sepia/2" do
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
      # Image.new/3 labels a one-band image sRGB, so it is converted to
      # three-band sRGB and toned.
      image = Image.new!(10, 10, color: 128, bands: 1)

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

  describe "Image.posterize/2" do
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

  describe "Image.multiply_alpha/2" do
    test "halves the alpha band at factor 0.5", %{cat: image} do
      [_, _, _, a0] = Image.get_pixel!(image, 270, 180)
      {:ok, half} = Image.multiply_alpha(image, 0.5)
      [_, _, _, a] = Image.get_pixel!(half, 270, 180)
      assert_in_delta a, a0 * 0.5, 1.0
    end

    test "factor 0.0 produces alpha = 0 (fully transparent)", %{cat: image} do
      {:ok, gone} = Image.multiply_alpha(image, 0.0)
      [_, _, _, a] = Image.get_pixel!(gone, 270, 180)
      assert a == 0
    end

    test "adds an opaque alpha band when missing, then scales", %{hk: image} do
      refute Image.has_alpha?(image)
      {:ok, half} = Image.multiply_alpha(image, 0.5)
      assert Image.has_alpha?(half)
      [_, _, _, a] = Image.get_pixel!(half, 100, 100)
      assert_in_delta a, 127, 1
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

  describe "Image.set_orientation/2" do
    test "writes the EXIF orientation header", %{hk: image} do
      {:ok, with_o} = Image.set_orientation(image, 6)
      assert Vix.Vips.Image.header_value(with_o, "orientation") == {:ok, 6}
    end

    test "leaves pixels untouched", %{hk: image} do
      orig = Image.get_pixel!(image, 100, 100)
      {:ok, with_o} = Image.set_orientation(image, 8)
      assert Image.get_pixel!(with_o, 100, 100) == orig
    end

    test "returns an error for out-of-range orientations", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 0}} =
               Image.set_orientation(image, 0)

      assert {:error, %Image.Error{reason: :invalid_argument, value: 9}} =
               Image.set_orientation(image, 9)
    end

    test "returns an error for an orientation of the wrong type", %{hk: image} do
      for orientation <- [nil, "", :"", :bad, [1], %{}] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^orientation}} =
                 Image.set_orientation(image, orientation),
               "#{inspect(orientation)} was not rejected"
      end
    end

    test "set_orientation!/2 raises Image.Error, not FunctionClauseError", %{hk: image} do
      assert_raise Image.Error, fn -> Image.set_orientation!(image, 0) end
    end
  end

  describe "add_alpha/2 with :opaque / :transparent" do
    test ":opaque produces alpha = 255 (standard RGBA)", %{hk: image} do
      {:ok, with_a} = Image.add_alpha(image, :opaque)
      [_, _, _, a] = Image.get_pixel!(with_a, 100, 100)
      assert a == 255
    end

    test ":transparent produces alpha = 0 (standard RGBA)", %{hk: image} do
      {:ok, with_a} = Image.add_alpha(image, :transparent)
      [_, _, _, a] = Image.get_pixel!(with_a, 100, 100)
      assert a == 0
    end

    test "integer values pass through unchanged", %{hk: image} do
      {:ok, with_a} = Image.add_alpha(image, 200)
      [_, _, _, a] = Image.get_pixel!(with_a, 100, 100)
      assert a == 200
    end
  end

  describe "Image.write/3 :lossy and :chroma_subsampling options" do
    test ":chroma_subsampling on JPEG controls chroma layout", %{hk: image} do
      {:ok, off} =
        Image.write(image, :memory, suffix: ".jpg", quality: 75, chroma_subsampling: :off)

      {:ok, default} = Image.write(image, :memory, suffix: ".jpg", quality: 75)

      # 4:4:4 (off) keeps full chroma resolution → file is larger
      # than the libvips default (which sub-samples at q=75).
      assert byte_size(off) > byte_size(default)
    end

    test ":chroma_subsampling :auto / :on / :off all valid on JPEG", %{hk: image} do
      for mode <- [:auto, :on, :off] do
        assert {:ok, _bytes} =
                 Image.write(image, :memory, suffix: ".jpg", chroma_subsampling: mode)
      end
    end

    test ":chroma_subsampling rejected on PNG", %{hk: image} do
      assert {:error, %Image.Error{}} =
               Image.write(image, :memory, suffix: ".png", chroma_subsampling: :on)
    end

    test ":lossy true/false on WebP toggles lossless wire format", %{hk: image} do
      {:ok, lossy} = Image.write(image, :memory, suffix: ".webp", quality: 75, lossy: true)

      {:ok, lossless} = Image.write(image, :memory, suffix: ".webp", quality: 75, lossy: false)

      # Lossless is dramatically larger than lossy.
      assert byte_size(lossless) > byte_size(lossy) * 2
    end

    test ":lossy rejected on JPEG", %{hk: image} do
      assert {:error, %Image.Error{}} = Image.write(image, :memory, suffix: ".jpg", lossy: true)
    end
  end
end
