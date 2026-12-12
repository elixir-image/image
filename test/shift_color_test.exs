defmodule Image.ShiftColorTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.Operation

  @photo "./test/support/images/Kip_small.jpg"
  @gain_map "./test/support/images/gain_map.jpg"

  # How far, in Lab, the rounding of each interpretation can move a color.
  @tolerances [srgb: 0.5, rgb16: 0.5, scrgb: 0.5, lab: 0.5, labs: 0.5, labq: 1, lch: 0.5] ++
                [cmc: 0.5, hsv: 4, xyz: 0.5, yxy: 0.5, oklab: 0.5, oklch: 0.5]

  # Left half red, right half blue.
  defp halves(left, right) do
    left = Image.new!(4, 4, color: left)
    right = Image.new!(4, 4, color: right)
    Image.join!([left, right], across: 2)
  end

  defp lab(image) do
    Operation.colourspace!(image, :VIPS_INTERPRETATION_LAB)
  end

  # A pixel of an image, in Lab.
  defp lab_pixel(image, x, y) do
    image
    |> lab()
    |> Image.get_pixel!(x, y)
  end

  # A color, in Lab.
  defp lab_color(color) do
    lab_pixel(Image.new!(1, 1, color: color), 0, 0)
  end

  defp assert_close(pixel, expected, tolerance) do
    for {value, expected} <- Enum.zip(pixel, expected) do
      assert_in_delta value, expected, tolerance
    end
  end

  # The bands of a LabQ image are not the numbers of its color.
  defp same_color(_image, :labq) do
    [200, 40, 40]
  end

  defp same_color(image, _interpretation) do
    Image.get_pixel!(image, 1, 1)
  end

  # The largest difference between two images, over all bands.
  defp difference(a, b) do
    a
    |> Operation.subtract!(b)
    |> Operation.abs!()
    |> Operation.max!()
    |> elem(0)
  end

  describe "shift_color/2 rendering" do
    test "the color becomes the new color" do
      image = halves([200, 40, 40], [40, 160, 60])
      {:ok, shifted} = Image.shift_color(image, color: [200, 40, 40], replace_with: "#2850c8")

      assert Image.get_pixel!(shifted, 1, 1) == [40, 80, 200]
      assert Image.get_pixel!(shifted, 6, 1) == [40, 160, 60]
    end

    test "a lighter and a darker shade stay lighter and darker" do
      image = halves([210, 60, 55], [160, 25, 30])
      options = [color: [190, 40, 40], replace_with: [40, 110, 60]]
      {:ok, shifted} = Image.shift_color(image, options)

      [before_light | _] = lab_pixel(image, 1, 1)
      [before_dark | _] = lab_pixel(image, 6, 1)
      [light | _] = lab_pixel(shifted, 1, 1)
      [dark | _] = lab_pixel(shifted, 6, 1)

      assert_in_delta light - dark, before_light - before_dark, 3
      assert light - dark > 8
    end

    # u = (d / threshold)^2 with d in a and b: sqrt(1 - u) of the difference in
    # a and b, and 1 - u of it in L.
    test "a pixel moves less the further it is from the color" do
      pixel = fn a ->
        Image.new!(1, 1, color: [50.0, a, 10.0], colorspace: :lab, format: {:f, 32})
      end

      color = lab_color(:teal)

      for distance <- [0.0, 10.0, 20.0, 35.0, 39.9] do
        image = pixel.(20.0 + distance)
        options = [color: [50.0, 20.0, 10.0], replace_with: :teal, threshold: 40]
        {:ok, shifted} = Image.shift_color(image, options)

        rest = 1 - :math.pow(distance / 40, 2)
        [to_l, to_a, to_b] = color

        assert_close(
          Image.get_pixel!(shifted, 0, 0),
          [
            50.0 + rest * (to_l - 50.0),
            20.0 + distance + :math.sqrt(rest) * (to_a - 20.0),
            10.0 + :math.sqrt(rest) * (to_b - 10.0)
          ],
          0.05
        )
      end
    end

    test "lightness does not decide a match" do
      image = Image.new!(1, 1, color: [5.0, 20.0, 10.0], colorspace: :lab, format: {:f, 32})
      options = [color: [95.0, 20.0, 10.0], replace_with: [95.0, 0.0, 0.0], threshold: 1]
      {:ok, shifted} = Image.shift_color(image, options)

      assert_close(Image.get_pixel!(shifted, 0, 0), [5.0, 0.0, 0.0], 0.001)
    end

    test "lightness stops at black" do
      image = Image.new!(1, 1, color: [20.0, 0.0, 0.0], colorspace: :lab, format: {:f, 32})
      {:ok, shifted} = Image.shift_color(image, color: :white, replace_with: :black)

      assert [+0.0, _a, _b] = Image.get_pixel!(shifted, 0, 0)
    end

    test "a threshold of 0 changes nothing, and a tiny one only the color itself" do
      image = halves([200, 40, 40], [201, 40, 40])
      options = [color: [200, 40, 40], replace_with: :blue]

      {:ok, unchanged} = Image.shift_color(image, [threshold: 0] ++ options)
      assert difference(unchanged, image) == 0

      for threshold <- [0.01, 1.0e-320] do
        {:ok, shifted} = Image.shift_color(image, [threshold: threshold] ++ options)
        refute Image.get_pixel!(shifted, 1, 1) == [200, 40, 40]
        assert Image.get_pixel!(shifted, 6, 1) == [201, 40, 40]
      end
    end
  end

  describe "shift_color/2 and the kind of image" do
    for {interpretation, tolerance} <- @tolerances do
      test "keeps a #{interpretation} image as it is, and shifts it" do
        interpretation = unquote(interpretation)

        image =
          [200, 40, 40]
          |> halves([40, 160, 60])
          |> Image.to_colorspace!(interpretation)

        {:ok, shifted} =
          Image.shift_color(image, color: :firebrick, replace_with: "#2850c8", threshold: 40)

        {:ok, exact} =
          Image.shift_color(image,
            color: same_color(image, unquote(interpretation)),
            replace_with: "#2850c8",
            threshold: 40
          )

        assert Image.shape(shifted) == Image.shape(image)
        assert Image.colorspace(shifted) == Image.colorspace(image)
        assert Vimage.format(shifted) == Vimage.format(image)
        assert Image.get_pixel!(shifted, 6, 1) == Image.get_pixel!(image, 6, 1)
        refute Image.get_pixel!(shifted, 1, 1) == Image.get_pixel!(image, 1, 1)

        assert_close(lab_pixel(exact, 1, 1), lab_color("#2850c8"), unquote(tolerance))
      end
    end

    test "pixels that do not match are the original ones" do
      photo = Image.open!(@photo)

      for interpretation <- [:srgb, :rgb16, :scrgb] do
        image = Image.to_colorspace!(photo, interpretation)
        options = [color: "#ff00ff", replace_with: :green, threshold: 5]
        {:ok, shifted} = Image.shift_color(image, options)

        assert difference(shifted, image) == 0
      end
    end

    test "scRGB above white is kept" do
      image = Image.new!(2, 2, color: [4.0, 2.5, 3.0], colorspace: :scrgb, format: {:f, 32})
      {:ok, shifted} = Image.shift_color(image, color: :lime, replace_with: :blue, threshold: 10)

      assert Image.get_pixel!(shifted, 0, 0) == [4.0, 2.5, 3.0]
    end

    test "the alpha band does not change" do
      for interpretation <- [:srgb, :rgb16, :scrgb, :bw] do
        image =
          [200, 40, 40, 90]
          |> halves([40, 160, 60, 0])
          |> Image.to_colorspace!(interpretation)

        {:ok, shifted} = Image.shift_color(image, color: "#c82828", replace_with: "#2850c880")

        assert Image.shape(shifted) == Image.shape(image)
        assert difference(shifted[-1], image[-1]) == 0
        refute difference(shifted, image) == 0
      end
    end

    test "a color can be a pixel of the image, with its alpha or without" do
      image = Image.new!(2, 2, color: [200, 40, 40, 90])

      for color <- [[200, 40, 40], [200, 40, 40, 90]] do
        {:ok, shifted} = Image.shift_color(image, color: color, replace_with: [40, 80, 200])
        assert Image.get_pixel!(shifted, 0, 0) == [40, 80, 200, 90]
      end
    end

    test "every pixel of a grey image moves by the same lightness" do
      for interpretation <- [:bw, :grey16] do
        image =
          [100, 100, 100]
          |> halves([160, 160, 160])
          |> Image.to_colorspace!(interpretation)

        {:ok, shifted} =
          Image.shift_color(image, color: "#646464", replace_with: :crimson, threshold: 1)

        assert Image.shape(shifted) == {8, 4, 1}
        assert Image.colorspace(shifted) == interpretation

        [crimson | _] = lab_color(:crimson)
        [grey | _] = lab_color("#646464")

        for x <- [1, 6] do
          [before | _] = lab_pixel(image, x, 1)
          [moved | _] = lab_pixel(shifted, x, 1)
          assert_in_delta moved - before, crimson - grey, 0.4
        end
      end
    end

    test "one band with the tag of a color image is grey" do
      for interpretation <- [:srgb, :rgb16, :scrgb] do
        image = Image.to_colorspace!(Image.new!(2, 2, color: "#646464"), interpretation)
        options = [color: "#646464", replace_with: "#969696"]
        {:ok, expected} = Image.shift_color(image, options)
        {:ok, shifted} = Image.shift_color(image[0], options)

        assert Image.shape(shifted) == {2, 2, 1}
        assert Image.colorspace(shifted) == interpretation

        assert_in_delta difference(shifted, expected[0]),
                        0,
                        1.0e-3 * 2 * hd(Image.get_pixel!(expected, 0, 0))
      end
    end

    test "images tagged :rgb and :multiband are sRGB, and keep the tag" do
      for tag <- [:VIPS_INTERPRETATION_RGB, :VIPS_INTERPRETATION_MULTIBAND] do
        image = Operation.copy!(Image.new!(2, 2, color: [200, 40, 40]), interpretation: tag)
        {:ok, shifted} = Image.shift_color(image, color: :firebrick, replace_with: :blue)

        assert Vimage.interpretation(shifted) == tag
        refute difference(shifted, image) == 0
      end
    end

    test "a CMYK image keeps its profile" do
      image =
        Image.new!(2, 2, color: [200, 40, 40])
        |> lab()
        |> Operation.icc_export!("output-profile": "cmyk", pcs: :VIPS_PCS_LAB)

      {:ok, profile} = Vimage.header_value(image, "icc-profile-data")

      {:ok, shifted} =
        Image.shift_color(image, color: Image.get_pixel!(image, 0, 0), replace_with: "#6a8f6a")

      assert {:ok, ^profile} = Vimage.header_value(shifted, "icc-profile-data")
      assert_close(lab_pixel(shifted, 0, 0), lab_color("#6a8f6a"), 4)
    end

    test "keeps the gain map" do
      image = Image.open!(@gain_map)
      {:ok, shifted} = Image.shift_color(image, color: :blue, replace_with: :red)
      {:ok, gain_map} = Image.GainMap.gain_map(image)
      {:ok, kept} = Image.GainMap.gain_map(shifted)

      assert Image.GainMap.gain_map?(shifted)
      assert difference(kept, gain_map) == 0
    end

    test "keeps the pages of an animation and the metadata" do
      image = Image.open!("./test/support/images/animated.webp", pages: :all)
      {:ok, shifted} = Image.shift_color(image, color: :blue, replace_with: :red)
      {:ok, fields} = Vimage.header_field_names(image)
      {:ok, kept} = Vimage.header_field_names(shifted)

      assert Image.pages(shifted) == Image.pages(image)
      assert Enum.sort(kept) == Enum.sort(fields)
    end
  end

  describe "shift_color/2 errors" do
    setup do
      [image: Image.new!(2, 2, color: :red)]
    end

    test "both colors are required", %{image: image} do
      for {options, missing} <- [
            {[], :color},
            {[replace_with: :blue], :color},
            {[color: :red], :replace_with}
          ] do
        assert {:error, %Image.Error{reason: :invalid_option, value: ^missing} = error} =
                 Image.shift_color(image, options)

        assert error.operation == :shift_color
      end
    end

    test "a bad color is an error that names the option", %{image: image} do
      bad =
        [nil, "", :"", "nope", :nope, [], [1], [nil, 1, 2], [300, 0, 0], %{}, {1, 2}] ++
          [-1, 256, 1.5, :none, :transparent, :opaque, :auto, String.duplicate("f", 10_000)]

      for color <- bad, key <- [:color, :replace_with] do
        options = Keyword.put([color: :red, replace_with: :blue], key, color)

        assert {:error, %Image.Error{reason: :invalid_option, value: value} = error} =
                 Image.shift_color(image, options)

        assert value == {key, color}
        assert error.operation == :shift_color
      end
    end

    test "a bad threshold or an unknown option is an error", %{image: image} do
      for option <- [threshold: -1, threshold: 1001, threshold: nil, threshold: "1", blend: true] do
        assert {:error, %Image.Error{reason: :invalid_option, value: ^option}} =
                 Image.shift_color(image, [option, color: :red, replace_with: :blue])
      end

      for options <- [nil, %{color: :red}, [1], "red"] do
        assert {:error, %Image.Error{reason: :invalid_option}} = Image.shift_color(image, options)
      end
    end

    test "an image without color is an error" do
      five_bands =
        Operation.copy!(Image.new!(2, 2, color: [1, 2, 3, 4, 5]),
          interpretation: :VIPS_INTERPRETATION_sRGB
        )

      {:ok, fourier} =
        Operation.copy(Image.new!(2, 2, color: :red), interpretation: :VIPS_INTERPRETATION_FOURIER)

      for image <- [five_bands, fourier] do
        assert {:error, %Image.Error{operation: :shift_color}} =
                 Image.shift_color(image, color: :red, replace_with: :blue)
      end

      assert {:error, %Image.Error{reason: :invalid_argument}} =
               Image.shift_color(nil, color: :red, replace_with: :blue)
    end
  end

  describe "shift_color!/2" do
    test "returns the image or raises" do
      image = Image.new!(2, 2, color: [200, 40, 40])
      shifted = Image.shift_color!(image, color: [200, 40, 40], replace_with: [40, 80, 200])
      assert Image.get_pixel!(shifted, 0, 0) == [40, 80, 200]

      assert_raise Image.Error, fn -> Image.shift_color!(image, color: :red) end
    end
  end
end
