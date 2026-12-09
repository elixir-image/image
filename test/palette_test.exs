defmodule Image.Palette.Test do
  use ExUnit.Case, async: true
  import Image.TestSupport

  doctest Image.Palette, except: [extract!: 2]
  doctest Image.ColorHistogram

  describe "Image.Palette.extract/2" do
    @image_path "Hong-Kong-2015-07-1998.jpg"

    test "returns at most :final SRGB swatches" do
      image = Image.open!(image_path(@image_path))
      {:ok, palette} = Image.Palette.extract(image)

      assert length(palette) <= 5
      assert Enum.all?(palette, &match?(%Color.SRGB{}, &1))
    end

    test ":final caps the output count" do
      image = Image.open!(image_path(@image_path))
      {:ok, palette} = Image.Palette.extract(image, final: 3)

      assert length(palette) <= 3
    end

    test "is deterministic" do
      image = Image.open!(image_path(@image_path))

      {:ok, p1} = Image.Palette.extract(image)
      {:ok, p2} = Image.Palette.extract(image, seed: 0)

      assert Enum.map(p1, &Color.to_hex!/1) == Enum.map(p2, &Color.to_hex!/1)
    end

    test "accepts other seeds" do
      image = Image.open!(image_path(@image_path))

      assert {:ok, [_ | _]} = Image.Palette.extract(image, seed: 1)
      assert {:ok, [_ | _]} = Image.Palette.extract(image, seed: 2)
    end

    test "sort: false skips the perceptual sort" do
      image = Image.open!(image_path(@image_path))

      {:ok, sorted} = Image.Palette.extract(image)
      {:ok, unsorted} = Image.Palette.extract(image, sort: false)

      # Same set of colours either way — sorting is a permutation.
      assert Enum.sort(Enum.map(sorted, &Color.to_hex!/1)) ==
               Enum.sort(Enum.map(unsorted, &Color.to_hex!/1))
    end

    test "small images (already under :longest_dim) skip the resize step" do
      image = Image.open!(image_path(@image_path))
      {:ok, tiny} = Image.thumbnail(image, 64)

      {:ok, palette} = Image.Palette.extract(tiny)
      refute Enum.empty?(palette)
    end

    test "extract!/2 returns the same palette as extract/2" do
      image = Image.open!(image_path(@image_path))

      assert {:ok, Image.Palette.extract!(image)} == Image.Palette.extract(image)
    end

    test "ignores transparent pixels" do
      red = Image.new!(4, 4, color: [255, 0, 0, 255])
      clear_green = Image.new!(4, 4, color: [0, 255, 0, 0])
      image = Image.join!([red, clear_green], across: 2)

      assert {:ok, [swatch]} = Image.Palette.extract(image)
      assert Color.to_hex!(swatch) == "#ff0000"
    end

    test "extract with default options" do
      {:ok, image} = Image.open(image_path("Hong-Kong-2015-07-1998.jpg"))
      assert {:ok, palette} = Image.Palette.extract(image)
      refute Enum.empty?(palette)
    end

    test "extract! with default options" do
      {:ok, image} = Image.open(image_path("Hong-Kong-2015-07-1998.jpg"))
      assert is_list(Image.Palette.extract!(image))
    end

    test "sort: nil returns unsorted swatches" do
      {:ok, palette} = Image.Palette.extract(Image.new!(20, 20, color: [10, 20, 30]), sort: nil)
      refute Enum.empty?(palette)
    end

    test "a 4-band image with some transparent pixels extracts from opaque pixels" do
      transparent = Image.new!(20, 20, color: [255, 0, 0, 0])
      opaque = Image.new!(10, 10, color: [0, 0, 255, 255])
      {:ok, composed} = Image.compose(transparent, opaque, x: 0, y: 0)

      assert {:ok, palette} = Image.Palette.extract(composed)
      refute Enum.empty?(palette)
    end

    test "a 16-bit image is converted to u8 before clustering" do
      rgb16 = Image.to_colorspace!(Image.new!(20, 20, color: [10, 20, 30]), :rgb16)
      assert {:ok, palette} = Image.Palette.extract(rgb16)
      refute Enum.empty?(palette)
    end
  end

  describe "Image.Palette.extract/2 with invalid input" do
    test "returns an atom reason for an invalid option value" do
      image = Image.new!(4, 4, color: :red)

      for options <- [[k: 0], [final: -1], [longest_dim: "300"], [sort: "hue"]] do
        assert {:error, %Image.Error{reason: :invalid_option}} =
                 Image.Palette.extract(image, options)
      end
    end

    test "returns :invalid_option for a sort strategy Color does not list" do
      image = Image.new!(4, 4, color: :red)

      for sort <- [:bogus, :"", "hue_lightness"] do
        assert {:error,
                %Image.Error{reason: :invalid_option, operation: :palette, value: {:sort, ^sort}}} =
                 Image.Palette.extract(image, sort: sort)
      end
    end

    test "accepts every listed sort strategy and false" do
      image = Image.new!(4, 4, color: :red)

      for sort <- Color.Palette.Sort.strategies() ++ [false, nil] do
        assert {:ok, [_ | _]} = Image.Palette.extract(image, sort: sort)
      end
    end

    test "returns an error for an invalid seed" do
      image = Image.new!(4, 4, color: :red)

      assert {:error, %Image.Error{reason: :invalid_option, operation: :palette}} =
               Image.Palette.extract(image, seed: 1.5)
    end

    test "returns an error for an image with no opaque pixels" do
      image = Image.new!(4, 4, color: [0, 0, 0, 0])

      assert {:error, %Image.Error{reason: :no_opaque_pixels}} = Image.Palette.extract(image)
    end

    test "extract!/2 raises" do
      assert_raise Image.Error, fn ->
        Image.Palette.extract!(Image.new!(4, 4, color: :red), k: 0)
      end
    end

    test "extract! raises on invalid options" do
      assert_raise Image.Error, fn ->
        Image.Palette.extract!(Image.new!(20, 20, color: [10, 20, 30]), k: 0)
      end
    end

    test "an invalid option returns an error" do
      assert {:error, %Image.Error{message: message}} =
               Image.Palette.extract(Image.new!(20, 20, color: [10, 20, 30]), final: 0)

      assert message =~ ":final"
    end
  end

  describe "Image.ColorHistogram.from_image/1" do
    test "means match Color's own sRGB to Oklab conversion" do
      for hex <- ["#ff0000", "#00ff00", "#0000ff", "#ffffff", "#000000", "#808080"] do
        {:ok, srgb} = Color.new(hex)
        {:ok, oklab} = Color.convert(srgb, Color.Oklab)
        rgb = [round(srgb.r * 255), round(srgb.g * 255), round(srgb.b * 255)]

        {:ok, %{bins: [{_index, {l, a, b}, 4}]}} =
          Image.ColorHistogram.from_image(Image.new!(2, 2, color: rgb))

        assert_in_delta l, oklab.l, 1.0e-9
        assert_in_delta a, oklab.a, 1.0e-9
        assert_in_delta b, oklab.b, 1.0e-9
      end
    end

    test "a bin's point is the mean of its pixels, not the bin centre" do
      # 200 and 202 share a 5-bit bin; their mean is 201.
      left = Image.new!(1, 1, color: [200, 0, 0])
      right = Image.new!(1, 1, color: [202, 0, 0])
      image = Image.join!([left, right], across: 2)

      assert {:ok, %{bins: [{_index, oklab, 2}], pixels: 2}} =
               Image.ColorHistogram.from_image(image)

      assert oklab == Image.ColorHistogram.to_oklab({201.0, 0.0, 0.0})
    end

    test "counts every pixel of the image" do
      image = Image.open!(image_path("Kamchatka-2019-8754.jpg"))
      {:ok, histogram} = Image.ColorHistogram.from_image(image)

      assert histogram.pixels == Image.width(image) * Image.height(image)
      assert Enum.all?(histogram.bins, fn {index, _oklab, _count} -> index in 0..32_767 end)
    end

    test "16-bit and greyscale images are binned at 8 bits per sRGB channel" do
      sixteen = Image.new!(2, 2, color: [65_535, 0, 0], colorspace: :rgb16)
      grey = Image.new!(2, 2, color: 255)

      assert {:ok, %{bins: [{31_744, _oklab, 4}]}} = Image.ColorHistogram.from_image(sixteen)
      assert {:ok, %{bins: [{32_767, _oklab, 4}]}} = Image.ColorHistogram.from_image(grey)
    end

    test "the index image agrees with the bins" do
      image = Image.open!(image_path("Kamchatka-2019-8754.jpg"))
      {:ok, histogram} = Image.ColorHistogram.from_image(image)
      {:ok, index} = Image.ColorHistogram.index_image(image)
      [pixel_index] = Image.get_pixel!(index, 10, 10)

      assert Enum.any?(histogram.bins, fn {bin, _oklab, _count} -> bin == pixel_index end)
    end
  end

  describe "Image.ColorHistogram conversions with invalid input" do
    # A value of the wrong type is rejected at the function head, as for
    # every other function, rather than failing inside the arithmetic.

    # The invalid values come from `Enum.random/1` so that the compiler's
    # type checker does not warn about a call it can prove is wrong.

    test "a non-numeric channel is rejected" do
      color = Enum.random([{:a, 1, 2}])

      assert_raise FunctionClauseError, fn -> Image.ColorHistogram.to_oklab(color) end
      assert_raise FunctionClauseError, fn -> Image.ColorHistogram.to_srgb(color) end
      assert_raise FunctionClauseError, fn -> Image.ColorHistogram.to_srgb_color(color) end
    end

    test "a bin index outside the bins is rejected" do
      for index <- [-1, 32_768, Enum.random([:a])] do
        assert_raise FunctionClauseError, fn -> Image.ColorHistogram.bin_centre(index) end
      end

      assert {251.5, 251.5, 251.5} = Image.ColorHistogram.bin_centre(32_767)
    end
  end

  describe "a truncated image" do
    # libvips reports a truncated JPEG opened with fail_on: :truncated
    # only when the pixels are read, so the error comes from the
    # histogram operations rather than from open.
    setup do
      Temp.track!()
      data = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))
      path = Temp.path!(suffix: ".jpg")
      File.write!(path, binary_part(data, 0, div(byte_size(data) * 9, 10)))
      {:ok, path: path}
    end

    test "returns an Image.Error from each function that reads its pixels", %{path: path} do
      for function <- [
            &Image.ColorHistogram.from_image/1,
            &Image.k_means/1,
            &Image.Palette.extract/1
          ] do
        image = Image.open!(path, access: :sequential, fail_on: :truncated)

        # The reason is libvips' message. libvips keeps one error buffer for
        # the whole process, so a failure in another async test can empty it
        # or replace its text; only its type is asserted.
        assert {:error, %Image.Error{reason: reason, operation: operation}} = function.(image)
        assert is_atom(operation) and not is_nil(operation)
        assert is_binary(reason)
      end
    end
  end
end
