defmodule Image.PixelTest do
  use ExUnit.Case, async: true

  doctest Image.Pixel

  alias Image.Pixel

  describe "to_pixel/3 against an sRGB image" do
    setup do
      {:ok, image} = Image.new(2, 2, color: :black)
      {:ok, image: image}
    end

    test "atom name", %{image: image} do
      assert {:ok, [255, 0, 0]} = Pixel.to_pixel(image, :red)
    end

    test "string name", %{image: image} do
      assert {:ok, [255, 0, 0]} = Pixel.to_pixel(image, "red")
    end

    test "hex string", %{image: image} do
      assert {:ok, [255, 0, 0]} = Pixel.to_pixel(image, "#ff0000")
    end

    test "short hex", %{image: image} do
      assert {:ok, [255, 0, 0]} = Pixel.to_pixel(image, "#f00")
    end

    test "integer list", %{image: image} do
      assert {:ok, [10, 20, 30]} = Pixel.to_pixel(image, [10, 20, 30])
    end

    test "float list", %{image: image} do
      assert {:ok, [255, 0, 0]} = Pixel.to_pixel(image, [1.0, 0.0, 0.0])
    end

    test "a mid grey is the same in every band", %{image: image} do
      # color 1.2.0 converted sRGB to sRGB through XYZ, and the float
      # drift gave [128, 127, 128]; color 1.3 returns it unchanged.
      assert {:ok, [128, 128, 128]} = Pixel.to_pixel(image, 0.5)
      assert {:ok, [128, 128, 128]} = Pixel.to_pixel(image, [0.5, 0.5, 0.5])
      assert {:ok, [128, 128, 128]} = Pixel.to_srgb(0.5)
    end

    test "Color.SRGB struct", %{image: image} do
      assert {:ok, [255, 0, 0]} =
               Pixel.to_pixel(image, %Color.SRGB{r: 1.0, g: 0.0, b: 0.0})
    end

    test "color from another space is converted to sRGB", %{image: image} do
      lab_red = %Color.Lab{l: 53.24, a: 80.09, b: 67.20}
      assert {:ok, [r, g, b]} = Pixel.to_pixel(image, lab_red)
      assert_in_delta r, 255, 1
      assert_in_delta g, 0, 1
      assert_in_delta b, 0, 1
    end

    test "hex with alpha is dropped on a 3-band image", %{image: image} do
      assert {:ok, [255, 0, 0]} = Pixel.to_pixel(image, "#ff000080")
    end

    test "the color atoms collapse to black", %{image: image} do
      assert {:ok, [0, 0, 0]} = Pixel.to_pixel(image, :transparent)
      assert {:ok, [0, 0, 0]} = Pixel.to_pixel(image, :none)
      assert {:ok, [0, 0, 0]} = Pixel.to_pixel(image, :opaque)
    end
  end

  describe "to_pixel/3 against an sRGB image with alpha" do
    setup do
      {:ok, image} = Image.new(2, 2, color: [0, 0, 0, 255])
      {:ok, image: image}
    end

    test "named color gets full opacity", %{image: image} do
      assert {:ok, [255, 0, 0, 255]} = Pixel.to_pixel(image, :red)
    end

    test "explicit :opacity option overrides", %{image: image} do
      assert {:ok, [255, 0, 0, 128]} = Pixel.to_pixel(image, :red, opacity: 0.5)
      assert {:ok, [255, 0, 0, 0]} = Pixel.to_pixel(image, :red, opacity: :transparent)
      assert {:ok, [255, 0, 0, 255]} = Pixel.to_pixel(image, :red, opacity: :opaque)
      assert {:ok, [255, 0, 0, 100]} = Pixel.to_pixel(image, :red, opacity: 100)
    end

    test "hex with alpha is preserved", %{image: image} do
      assert {:ok, [255, 0, 0, 128]} = Pixel.to_pixel(image, "#ff000080")
    end

    test "transparent / none yield zero alpha", %{image: image} do
      assert {:ok, [0, 0, 0, 0]} = Pixel.to_pixel(image, :transparent)
      assert {:ok, [0, 0, 0, 0]} = Pixel.to_pixel(image, :none)
    end

    test "opaque yields full alpha", %{image: image} do
      assert {:ok, [0, 0, 0, 255]} = Pixel.to_pixel(image, :opaque)
    end

    test "a list one band short gains the missing alpha", %{image: image} do
      assert {:ok, [255, 0, 0, 255]} = Pixel.to_pixel(image, [255, 0, 0])
    end

    test ":opacity applies to a pre-encoded list color", %{image: image} do
      assert {:ok, [255, 0, 0, 128]} = Pixel.to_pixel(image, [255, 0, 0, 255], opacity: 0.5)
    end

    test ":opacity applies to a list color that needs resolving", %{image: image} do
      assert {:ok, [255, 0, 0, 128]} = Pixel.to_pixel(image, [1.0, 0.0, 0.0], opacity: 0.5)
    end
  end

  describe "put_alpha/3" do
    test "replaces the alpha component of a pixel" do
      image = Image.new!(2, 2, color: [0, 0, 0, 255])

      assert Pixel.put_alpha([255, 0, 0, 255], image, 0.5) == {:ok, [255, 0, 0, 128]}
      assert Pixel.put_alpha([255, 0, 0, 255], image, :transparent) == {:ok, [255, 0, 0, 0]}
    end

    test "scales the alpha to the image's band" do
      image = Image.to_colorspace!(Image.new!(2, 2, color: [0, 0, 0, 255]), :rgb16)

      assert Pixel.put_alpha([65_535, 0, 0, 65_535], image, 0.5) == {:ok, [65_535, 0, 0, 32_768]}
    end

    test "leaves a pixel alone when the image has no alpha band" do
      image = Image.new!(2, 2, color: [0, 0, 0])

      assert Pixel.put_alpha([255, 0, 0], image, 0.5) == {:ok, [255, 0, 0]}
    end
  end

  describe "to_pixel/3 fits a list color to the image band count" do
    test "a list one band over a non-alpha image loses the extra value" do
      {:ok, image} = Image.new(2, 2, color: [0, 0, 0])

      assert {:ok, [255, 0, 0]} = Pixel.to_pixel(image, [255, 0, 0, 255])
    end
  end

  describe "to_pixel/3 against a Lab image" do
    setup do
      {:ok, image} = Image.new(2, 2, color: :black)
      {:ok, image} = Image.to_colorspace(image, :lab)
      {:ok, image: image}
    end

    test "named red is converted to Lab red, not [255, 0, 0]", %{image: image} do
      assert {:ok, [l, a, b]} = Pixel.to_pixel(image, :red)
      assert_in_delta l, 53.24, 0.1
      assert_in_delta a, 80.09, 0.1
      assert_in_delta b, 67.20, 0.1
    end

    test "Color.Lab struct passes through", %{image: image} do
      lab_blue = %Color.Lab{l: 32.30, a: 79.20, b: -107.86}
      assert {:ok, [l, a, b]} = Pixel.to_pixel(image, lab_blue)
      assert_in_delta l, 32.30, 0.001
      assert_in_delta a, 79.20, 0.001
      assert_in_delta b, -107.86, 0.001
    end

    test "white is L≈100, a≈0, b≈0", %{image: image} do
      assert {:ok, [l, a, b]} = Pixel.to_pixel(image, :white)
      assert_in_delta l, 100.0, 0.5
      assert_in_delta a, 0.0, 0.5
      assert_in_delta b, 0.0, 0.5
    end
  end

  describe "to_pixel/3 in every libvips color space" do
    # A color drawn into an image in each space, and the image converted
    # back to sRGB, must come back as the same color.
    test "a background round-trips through each color space, with and without alpha" do
      for base <- [[100, 150, 200], [100, 150, 200, 255]],
          colorspace <- [:xyz, :yxy, :oklab, :oklch, :cmc, :lab, :lch] do
        {:ok, converted} = Image.to_colorspace(Image.new!(4, 4, color: base), colorspace)
        {:ok, embedded} = Image.embed(converted, 8, 8, x: 2, y: 2, background: :red)
        {:ok, srgb} = Image.to_colorspace(embedded, :srgb)
        [r, g, b | _] = Image.get_pixel!(srgb, 0, 0)

        assert {r, g, b} == {255, 0, 0},
               "#{colorspace} background came back as #{inspect({r, g, b})}"
      end
    end

    test "values follow libvips' scale for each space" do
      expectations = [
        xyz: [41.246, 21.267, 1.933],
        yxy: [21.267, 0.64, 0.33],
        oklab: [0.628, 0.225, 0.126],
        oklch: [0.628, 0.258, 29.234]
      ]

      for {colorspace, expected} <- expectations do
        {:ok, image} = Image.to_colorspace(Image.new!(2, 2, color: :black), colorspace)
        {:ok, pixel} = Pixel.to_pixel(image, :red)

        for {value, expected_value} <- Enum.zip(pixel, expected) do
          assert_in_delta value, expected_value, 0.001
        end
      end
    end

    test "a LabQ image receives three Lab floats" do
      {:ok, labq} = Image.to_colorspace(Image.new!(4, 4, color: [100, 150, 200]), :labq)
      assert {:ok, [l, a, b]} = Pixel.to_pixel(labq, :red)
      assert_in_delta l, 53.241, 0.01
      assert_in_delta a, 80.092, 0.01
      assert_in_delta b, 67.203, 0.01

      assert {:ok, embedded} = Image.embed(labq, 8, 8, x: 2, y: 2, background: :red)
      assert {:ok, srgb} = Image.to_colorspace(embedded, :srgb)
      # LabQ packs `a` and `b` into 11 bits, so the color is close rather than exact.
      [r, g, b] = Image.get_pixel!(srgb, 0, 0)
      assert r > 250 and g < 5 and b < 20
    end

    test "an interpretation that is not a color space returns an error" do
      {:ok, histogram} = Image.histogram(Image.new!(4, 4, color: :red))
      assert Image.colorspace(histogram) == :histogram

      assert {:error, %Image.Error{reason: :unsupported_interpretation}} =
               Pixel.to_pixel(histogram, :red)
    end
  end

  describe "to_pixel/3 alpha scale matches the interpretation's max alpha" do
    defp with_alpha(colorspace) do
      {:ok, srgba} = Image.new(2, 2, color: [10, 20, 30, 255])
      {:ok, image} = Image.to_colorspace(srgba, colorspace)
      image
    end

    test "opaque alpha resolves to 255 for every 0..255-scale interpretation" do
      for colorspace <- [
            :srgb,
            :cmyk,
            :hsv,
            :bw,
            :lab,
            :lch,
            :labs,
            :oklab,
            :oklch,
            :xyz,
            :yxy,
            :cmc
          ] do
        image = with_alpha(colorspace)
        {:ok, pixel} = Pixel.to_pixel(image, :red, opacity: :opaque)
        assert List.last(pixel) == 255, "#{colorspace} opaque alpha was #{List.last(pixel)}"
      end
    end

    test "scRGB opaque alpha stays 1.0" do
      image = with_alpha(:scrgb)
      assert {:ok, [_r, _g, _b, alpha]} = Pixel.to_pixel(image, :red, opacity: :opaque)
      assert alpha == 1.0
    end

    test "a plain color (no explicit :opacity) also synthesizes opaque 255 on Lab" do
      image = with_alpha(:lab)
      assert {:ok, [_l, _a, _b, 255]} = Pixel.to_pixel(image, :red)
    end

    test "alpha 0.5 resolves to 128 on Lab" do
      image = with_alpha(:lab)
      assert {:ok, [_l, _a, _b, alpha]} = Pixel.to_pixel(image, :red, opacity: 0.5)
      assert alpha == 128
    end

    # Rounding a float to a byte first would put 0.5 at 128/255.
    test "a float alpha scales directly to the encoder's alpha range" do
      {:ok, scrgb} = Pixel.to_pixel(with_alpha(:scrgb), :red, opacity: 0.5)
      assert List.last(scrgb) == 0.5

      {:ok, grey16} = Pixel.to_pixel(with_alpha(:grey16), :red, opacity: 0.5)
      assert List.last(grey16) == 32_768
    end
  end

  describe "to_pixel/3 against a CMYK image" do
    setup do
      {:ok, image} = Image.new(2, 2, color: :black)
      {:ok, image} = Image.to_colorspace(image, :cmyk)
      {:ok, image: image}
    end

    test "named red is converted to CMYK with 4 channels", %{image: image} do
      assert {:ok, [c, m, y, k]} = Pixel.to_pixel(image, :red)
      # Red in CMYK is roughly (0, 255, 255, 0)
      assert c == 0
      assert m == 255
      assert y == 255
      assert k == 0
    end

    test "white is (0, 0, 0, 0)", %{image: image} do
      assert {:ok, [0, 0, 0, 0]} = Pixel.to_pixel(image, :white)
    end
  end

  describe "to_pixel/3 against a 16-bit CMYK image" do
    setup do
      {:ok, image} = Image.to_colorspace(Image.new!(4, 4, color: :white), :cmyk, depth: 16)
      {:ok, untagged} = Image.ICCProfile.remove(image)
      {:ok, transparent} = Vix.Vips.Operation.bandjoin_const(image, [65_535.0])
      {:ok, image: image, untagged: untagged, transparent: transparent}
    end

    test "gives inks of 16 bits, the 8-bit ones scaled", %{image: image} do
      {:ok, eight_bit} = Image.to_colorspace(Image.new!(4, 4, color: :white), :cmyk, [])

      for color <- [:red, [128, 128, 128], "#336699"] do
        {:ok, inks} = Pixel.to_pixel(image, color)
        {:ok, eight_bit_inks} = Pixel.to_pixel(eight_bit, color)

        for {ink, eight_bit_ink} <- Enum.zip(inks, eight_bit_inks) do
          assert_in_delta ink / 257, eight_bit_ink, 1
        end
      end
    end

    test "without a profile, and with an alpha band", context do
      assert Pixel.to_pixel(context.untagged, :red) == {:ok, [0, 65_535, 65_535, 0]}

      assert {:ok, [_c, _m, _y, _k, 32_768]} =
               Pixel.to_pixel(context.transparent, :red, opacity: 0.5)

      assert Pixel.alpha_for(context.transparent, :opaque) == {:ok, 65_535}
    end

    test "takes four inks of 16 bits as they are", %{image: image} do
      inks = [0, 52_933, 39_511, 5_894]
      assert Pixel.to_pixel(image, inks) == {:ok, inks}
    end

    test "draws the color by every route", %{image: image} do
      {:ok, inks} = Pixel.to_pixel(image, :red)
      mask = Image.new!(4, 4, bands: 1, color: 255)

      for {:ok, drawn} <- [
            Image.Draw.rect(image, 0, 0, 2, 2, color: :red),
            Image.mutate(image, &Image.Draw.rect(&1, 0, 0, 2, 2, color: :red)),
            Image.embed(image, 6, 6, x: 2, y: 2, background: :red),
            Image.if_then_else(mask, :red, image)
          ] do
        assert Image.get_pixel!(drawn, 0, 0) == inks
      end
    end
  end

  describe "to_pixel/3 against a mutable image" do
    test "encodes for its color space and depth, as a draw on the image does" do
      {:ok, rgb16} = Image.to_colorspace(Image.new!(4, 4, color: :black), :rgb16)
      {:ok, grey16} = Image.to_colorspace(Image.new!(4, 4, color: :black), :grey16)
      {:ok, cmyk} = Image.to_colorspace(Image.new!(4, 4, color: :black), :cmyk)
      {:ok, cmyk} = Image.ICCProfile.remove(cmyk)
      {:ok, lab} = Image.to_colorspace(Image.new!(4, 4, color: :black), :lab)

      for image <- [rgb16, Image.add_alpha!(rgb16, :opaque), grey16, cmyk, lab],
          color <- [:red, [128, 128, 128], "#33669980"] do
        {:ok, drawn} = Image.Draw.rect(image, 0, 0, 2, 2, color: color)
        {:ok, changed} = Image.mutate(image, &Image.Draw.rect(&1, 0, 0, 2, 2, color: color))

        assert Image.get_pixel!(changed, 0, 0) == Image.get_pixel!(drawn, 0, 0),
               inspect({Image.colorspace(image), color})
      end
    end
  end

  describe "to_pixel/3 against a B/W image" do
    setup do
      {:ok, image} = Image.new(2, 2, color: 0, bands: 1)
      {:ok, image: image}
    end

    test "a grey keeps its value", %{image: image} do
      for value <- 0..255 do
        hex = "#" <> String.duplicate(Base.encode16(<<value>>), 3)

        for color <- [value, [value, value, value], hex] do
          assert Pixel.to_pixel(image, color) == {:ok, [value]}
        end
      end

      assert Pixel.to_pixel(image, 0.5) == {:ok, [128]}
      assert Pixel.to_pixel(image, [0.5, 0.5, 0.5]) == {:ok, [128]}
    end

    test "a color becomes the grey that libvips converts it to", %{image: image} do
      for color <- [:red, :lime, :blue, :yellow, :teal, :crimson, "#804020", "#c8c832"] do
        converted =
          1
          |> Image.new!(1, color: color)
          |> Image.to_colorspace!(:bw)
          |> Image.get_pixel!(0, 0)

        assert {:ok, [grey]} = Pixel.to_pixel(image, color)
        assert_in_delta grey, hd(converted), 1
      end
    end

    test "a color outside the range of the image is clamped", %{image: image} do
      assert Pixel.to_pixel(image, %Color.Lab{l: 120.0, a: 0.0, b: 0.0}) == {:ok, [255]}
      assert Pixel.to_pixel(image, %Color.Lab{l: -5.0, a: 0.0, b: 0.0}) == {:ok, [0]}
    end

    test "white is 255, black is 0", %{image: image} do
      assert {:ok, [white]} = Pixel.to_pixel(image, :white)
      assert white == 255
      assert {:ok, [0]} = Pixel.to_pixel(image, :black)
    end
  end

  describe "to_pixel/3 against an scRGB image" do
    setup do
      {:ok, image} = Image.new(2, 2, color: :black)
      {:ok, image} = Image.to_colorspace(image, :scrgb)
      {:ok, image: image}
    end

    test "round trips through libvips back to the requested sRGB color", %{image: image} do
      colors = [
        "#000000",
        "#010101",
        "#404040",
        "#808080",
        "#fefefe",
        "#ffffff",
        "#4080c0",
        "#663399"
      ]

      for color <- colors do
        {:ok, pixel} = Pixel.to_pixel(image, color)
        {:ok, drawn} = Image.Draw.rect(image, 0, 0, 2, 2, color: pixel)
        {:ok, srgb} = Image.to_colorspace(drawn, :srgb)

        assert {:ok, actual} = Image.get_pixel(srgb, 0, 0)
        assert {:ok, expected} = Pixel.to_srgb(color)
        assert actual == expected, "#{inspect(color)} round tripped to #{inspect(actual)}"
      end
    end

    test "a float list passes through unclamped", %{image: image} do
      assert Pixel.to_pixel(image, [2.5, 0.0, -0.1]) == {:ok, [2.5, 0.0, -0.1]}
    end
  end

  describe "to_pixel/3 against a single band scRGB image" do
    setup do
      {:ok, image} = Image.new(2, 2, color: :black)
      {:ok, scrgb} = Image.to_colorspace(image, :scrgb)
      {:ok, image: hd(Image.split_bands(scrgb))}
    end

    test "resolves to the color's CIE Y", %{image: image} do
      for color <- [:white, :black, "#808080", :red, :lime, :blue, "#663399"] do
        assert {:ok, [y]} = Pixel.to_pixel(image, color)
        assert {:ok, %Color.XYZ{y: expected}} = Color.convert(color, Color.XYZ)
        assert_in_delta y, expected, 0.0001, "#{inspect(color)} resolved to #{y}"
      end
    end
  end

  describe "strip_alpha/2" do
    test "drops the last band of a full pixel on an alpha image" do
      {:ok, image} = Image.new(2, 2, color: [0, 0, 0, 255])

      assert [255, 0, 0] == Pixel.strip_alpha([255, 0, 0, 128], image)
    end

    test "returns the pixel unchanged on an image without alpha" do
      {:ok, image} = Image.new(2, 2, color: [0, 0, 0])

      assert [255, 0, 0] == Pixel.strip_alpha([255, 0, 0], image)
    end

    test "returns a pixel shorter than the image's bands unchanged" do
      {:ok, image} = Image.new(2, 2, color: [0, 0, 0, 255])

      assert [255, 0, 0] == Pixel.strip_alpha([255, 0, 0], image)
    end
  end

  describe "alpha_for/2 on an 8-bit image" do
    defp srgb, do: Image.new!(2, 2, color: [0, 0, 0, 255])

    test "atoms" do
      assert {:ok, 0} = Pixel.alpha_for(srgb(), :transparent)
      assert {:ok, 255} = Pixel.alpha_for(srgb(), :opaque)
    end

    test "integers" do
      assert {:ok, 0} = Pixel.alpha_for(srgb(), 0)
      assert {:ok, 128} = Pixel.alpha_for(srgb(), 128)
      assert {:ok, 255} = Pixel.alpha_for(srgb(), 255)
    end

    test "floats" do
      assert {:ok, 0} = Pixel.alpha_for(srgb(), 0.0)
      assert {:ok, 128} = Pixel.alpha_for(srgb(), 0.5)
      assert {:ok, 255} = Pixel.alpha_for(srgb(), 1.0)
    end

    test "out of range" do
      assert {:error, _} = Pixel.alpha_for(srgb(), -1)
      assert {:error, _} = Pixel.alpha_for(srgb(), 256)
      assert {:error, _} = Pixel.alpha_for(srgb(), 2.0)
      assert {:error, _} = Pixel.alpha_for(srgb(), :blue)
    end
  end

  describe "alpha_for/2 on other interpretations" do
    test "a 16-bit image scales to 0..65535" do
      image = with_alpha(:rgb16)

      assert {:ok, 0} = Pixel.alpha_for(image, :transparent)
      assert {:ok, 65_535} = Pixel.alpha_for(image, :opaque)
      assert {:ok, 32_768} = Pixel.alpha_for(image, 0.5)
      assert {:ok, 32_896} = Pixel.alpha_for(image, 128)
    end

    test "an scRGB image scales to 0.0..1.0" do
      image = with_alpha(:scrgb)

      assert Pixel.alpha_for(image, :transparent) == {:ok, 0.0}
      assert Pixel.alpha_for(image, :opaque) == {:ok, 1.0}
      assert Pixel.alpha_for(image, 0.5) == {:ok, 0.5}
    end

    test "Lab and LCH keep a 0..255 alpha despite their float color bands" do
      assert {:ok, 255} = Pixel.alpha_for(with_alpha(:lab), :opaque)
      assert {:ok, 128} = Pixel.alpha_for(with_alpha(:lch), 0.5)
    end
  end

  describe "to_pixel/3 pre-encoded list detection" do
    test "an in-range integer list passes through unchanged for an rgb16 image" do
      image = Image.new!(2, 2, color: :black) |> Image.to_colorspace!(:rgb16)
      assert Pixel.to_pixel(image, [10, 20, 30]) == {:ok, [10, 20, 30]}
    end

    test "a float list passes through unchanged for a lab image" do
      image = Image.new!(2, 2, color: :black) |> Image.to_colorspace!(:lab)
      assert Pixel.to_pixel(image, [50.0, 10.0, 10.0]) == {:ok, [50.0, 10.0, 10.0]}
    end

    test "a list for an unsupported interpretation is not pre-encoded and errors" do
      image = Image.new!(2, 2, color: :black)
      {:ok, fourier} = Vix.Vips.Operation.copy(image, interpretation: :VIPS_INTERPRETATION_FOURIER)

      assert {:error, %Image.Error{reason: :unsupported_interpretation, value: :fourier}} =
               Pixel.to_pixel(fourier, [1, 2, 3])
    end

    test "a non-pre-encoded float list on a mutable image is converted" do
      image = Image.new!(2, 2, color: :black)

      {:ok, _image} =
        Image.mutate(image, fn mutable ->
          send(self(), {:pixel, Pixel.to_pixel(mutable, [0.5, 0.5, 0.5])})
          :ok
        end)

      assert_received {:pixel, {:ok, [r, g, b]}}
      assert Enum.all?([r, g, b], &(&1 in 127..128))
    end
  end

  describe "to_pixel/3 interpretation targets" do
    test "a 1-band grey16 image encodes to a single ushort luminance value" do
      image =
        2
        |> Image.new!(2, color: :black)
        |> Image.to_colorspace!(:grey16)

      assert Pixel.to_pixel(image, :red) == {:ok, [32_670]}
      assert Pixel.to_pixel(image, 0.5) == {:ok, [32_768]}

      for value <- 0..255 do
        assert Pixel.to_pixel(image, value) == {:ok, [value * 257]}
      end
    end

    test "a 1-band lab image truncates the pixel to the band count" do
      lab = Image.new!(2, 2, color: :black) |> Image.to_colorspace!(:lab)
      band0 = lab[0]

      assert {:ok, [l]} = Pixel.to_pixel(band0, :red)
      assert_in_delta l, 53.24, 0.01
    end

    test "an image with more bands than the encoded pixel is padded" do
      image = Image.new!(2, 2, color: :black)
      {:ok, six_band} = Vix.Vips.Operation.bandjoin([image, image])

      assert {:ok, pixel} = Pixel.to_pixel(six_band, :red)
      assert length(pixel) == 6
      assert pixel == [255, 0, 0, 255, 255, 255]
    end
  end

  describe "to_pixel!/3 and to_srgb!/1, and out-of-gamut clamping" do
    test "to_pixel! raises on an invalid color" do
      image = Image.new!(2, 2, color: :black)

      assert_raise Image.Error, fn ->
        Pixel.to_pixel!(image, "no-such-color")
      end
    end

    test "to_srgb! returns a pixel and raises on an invalid color" do
      assert Pixel.to_srgb!(:red) == [255, 0, 0]

      assert_raise Image.Error, fn ->
        Pixel.to_srgb!("no-such-color")
      end
    end

    test "out of gamut colors are clamped to the channel range" do
      assert Pixel.to_srgb(%Color.Lab{l: 150.0, a: 0.0, b: 0.0}) == {:ok, [255, 255, 255]}
      assert Pixel.to_srgb(%Color.Lab{l: -10.0, a: 0.0, b: 0.0}) == {:ok, [0, 0, 0]}
    end
  end
end
