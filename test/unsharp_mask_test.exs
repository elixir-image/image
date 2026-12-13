defmodule Image.UnsharpMaskTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Operation

  # Grey 100 with one pixel of `value` in the middle.
  defp dot(value) do
    21
    |> Image.new!(21, color: [100, 100, 100])
    |> Image.Draw.point!(10, 10, color: [value, value, value])
  end

  defp pixel(image, x, y) do
    image
    |> Image.get_pixel!(x, y)
    |> hd()
  end

  defp largest_difference(left, right) do
    {:ok, difference} = Operation.subtract(left, right)
    {:ok, size} = Operation.abs(difference)
    {:ok, {largest, _}} = Operation.max(size)
    largest
  end

  # What a gaussian of `sigma`, cut off at `radius`, leaves of a pixel.
  defp centre_weight(sigma, radius) do
    weights = for x <- -radius..radius, do: :math.exp(-x * x / (2 * sigma * sigma))
    :math.pow(1 / Enum.sum(weights), 2)
  end

  describe "unsharp_mask/2" do
    test "adds the difference from a 3x3 average for `average: :box`" do
      sharpened = Image.unsharp_mask!(dot(109), average: :box, amount: 2)

      # The average is 101 in the square around the dot and 100 elsewhere.
      assert pixel(sharpened, 10, 10) == 109 + 2 * (109 - 101)
      assert pixel(sharpened, 9, 9) == 100 + 2 * (100 - 101)
      assert pixel(sharpened, 8, 10) == 100
    end

    test "a larger `:radius` widens the box" do
      sharpened = Image.unsharp_mask!(dot(125), average: :box, radius: 2)

      assert pixel(sharpened, 10, 10) == 125 + (125 - 101)
      assert pixel(sharpened, 8, 8) == 99
      assert pixel(sharpened, 7, 10) == 100
    end

    test "adds the difference from a gaussian average" do
      for sigma <- [0.5, 1.0, 1.7], amount <- [0.5, 1.0, 3] do
        sharpened = Image.unsharp_mask!(dot(140), sigma: sigma, amount: amount)
        average = 100 + 40 * centre_weight(sigma, ceil(4 * sigma))

        assert_in_delta pixel(sharpened, 10, 10), 140 + amount * (140 - average), 0.51
      end
    end

    test "`:radius` cuts the gaussian off" do
      sharpened = Image.unsharp_mask!(dot(140), sigma: 2.0, radius: 1)
      average = 100 + 40 * centre_weight(2.0, 1)

      assert_in_delta pixel(sharpened, 10, 10), 140 + (140 - average), 0.51
      assert pixel(sharpened, 8, 10) == 100
    end

    test "the default sharpens by sigma 1.0 and amount 1.0" do
      assert Image.to_list(Image.unsharp_mask!(dot(140))) ==
               Image.to_list(Image.unsharp_mask!(dot(140), sigma: 1.0, amount: 1.0, radius: 4))
    end

    test "`:threshold` leaves small differences, as a share of the full range" do
      # The dot differs from its average by 8, the pixels round it by 1.
      options = [average: :box, amount: 2]
      above = Image.unsharp_mask!(dot(109), [threshold: 7 / 255] ++ options)
      below = Image.unsharp_mask!(dot(109), [threshold: 9 / 255] ++ options)

      assert {pixel(above, 10, 10), pixel(above, 9, 9)} == {125, 100}
      assert {pixel(below, 10, 10), pixel(below, 9, 9)} == {109, 100}
    end

    test "`:threshold` uses the range of a 16-bit and of a linear light image" do
      for colorspace <- [:rgb16, :scrgb] do
        image = Image.to_colorspace!(dot(250), colorspace)
        original = pixel(image, 10, 10)

        assert pixel(Image.unsharp_mask!(image, threshold: 0.1), 10, 10) != original
        assert pixel(Image.unsharp_mask!(image, threshold: 1), 10, 10) == original
      end
    end

    test "a negative amount takes the difference away, and clips" do
      for sigma <- [0.5, 1.7], amount <- [-0.5, -1, -3] do
        blurred = Image.unsharp_mask!(dot(140), sigma: sigma, amount: amount)
        average = 100 + 40 * centre_weight(sigma, ceil(4 * sigma))

        assert_in_delta pixel(blurred, 10, 10), 140 + amount * (140 - average), 0.51
      end

      assert pixel(Image.unsharp_mask!(dot(250), amount: -50), 10, 10) == 0
      assert pixel(Image.unsharp_mask!(dot(5), amount: -50), 10, 10) == 255
    end

    test "an amount of 0 changes nothing" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)
      assert Image.to_list(Image.unsharp_mask!(image, amount: 0)) == Image.to_list(image)
    end

    test "clips at the ends of the range instead of wrapping" do
      assert pixel(Image.unsharp_mask!(dot(250), amount: 50), 10, 10) == 255
      assert pixel(Image.unsharp_mask!(dot(5), amount: 50), 10, 10) == 0
    end

    test "gives what sharpening the image on an opaque background gives" do
      cat = Image.open!(image_path("cat.png"), access: :random)

      # Clipping differs on an extreme background, so the pixels are compared on
      # greys, and most of them rather than all.
      for background <- [[128, 128, 128], [100, 140, 90]],
          options <- [[amount: 0.5], [average: :box, amount: 0.5]] do
        on = &Image.flatten!(&1, background: background)
        sharpened_then_flat = cat |> Image.unsharp_mask!(options) |> on.()
        flat_then_sharpened = cat |> on.() |> Image.unsharp_mask!(options)

        {:ok, difference} = Operation.subtract(sharpened_then_flat, flat_then_sharpened)
        {:ok, difference} = Operation.abs(difference)
        assert Operation.avg!(difference) < 0.1
      end
    end

    test "does not show the color that transparent pixels hide" do
      square = fn hidden ->
        40
        |> Image.new!(40, color: hidden ++ [0], bands: 4)
        |> Image.Draw.rect!(10, 10, 20, 20, color: [200, 50, 90, 255])
      end

      for alpha <- [:sharpen, :keep], options <- [[], [radius: 60, sigma: 20]] do
        options = [alpha: alpha] ++ options
        black = Image.unsharp_mask!(square.([0, 0, 0]), options)
        green = Image.unsharp_mask!(square.([0, 255, 0]), options)
        assert Image.to_list(black) == Image.to_list(green)
      end
    end

    # The operations of 30 calls stop the VM when they are all pending.
    test "can be repeated on an image with an alpha band" do
      image = Image.rounded!(Image.new!(64, 64, color: [200, 50, 90]))
      sharpened = Enum.reduce(1..30, image, fn _index, image -> Image.unsharp_mask!(image) end)

      assert {:ok, _png} = Image.write(sharpened, :memory, suffix: ".png")
    end

    test "leaves an image that can be read only once to be used again" do
      thumbnail = Image.thumbnail!(image_path("cat.png"), 300)
      sharpened = Image.unsharp_mask!(thumbnail)

      composed = Image.compose!(sharpened, thumbnail)

      assert {:ok, _png} = Image.write(composed, :memory, suffix: ".png")
    end

    test "leaves an opaque alpha band opaque and the colors as without one" do
      photo = Image.open!(image_path("Kip_small.jpg"), access: :random)
      opaque = Image.add_alpha!(photo, :opaque)

      for options <- [[], [amount: 4, threshold: 0.02], [alpha: :keep]] do
        {colors, alpha} = opaque |> Image.unsharp_mask!(options) |> Image.split_alpha()
        assert largest_difference(colors, Image.unsharp_mask!(photo, options)) <= 1
        assert Image.to_list(alpha) == Image.to_list(elem(Image.split_alpha(opaque), 1))
      end
    end

    # The average at full size, whatever its radius.
    defp full_size(image, options) do
      {:ok, validated} = Image.Options.UnsharpMask.validate_options(options)
      options = Map.merge(validated, Map.new(options))

      weights =
        for x <- -options.radius..options.radius do
          if options.average == :box do
            1.0
          else
            :math.exp(-x * x / (2 * options.sigma * options.sigma))
          end
        end

      total = Enum.sum(weights)
      row = Enum.map(weights, &(&1 / total))
      {:ok, mask} = Vix.Vips.Image.new_matrix_from_array(length(row), 1, [row])
      average = Operation.convsep!(image, mask, precision: :VIPS_PRECISION_FLOAT)
      added = Operation.linear!(Operation.subtract!(image, average), [options.amount], [0.0])

      image
      |> Operation.add!(added)
      |> Operation.round!(:VIPS_OPERATION_ROUND_RINT)
      |> Operation.cast!(:VIPS_FORMAT_UCHAR)
    end

    test "a wide average gives what it gives at full size" do
      photo = Image.open!(image_path("Kip_small.jpg"), access: :random)
      strip = Image.crop!(photo, 0, 0, 200, 5)

      for image <- [photo, strip],
          options <- [
            [sigma: 12],
            [sigma: 40],
            [sigma: 100, radius: 50],
            [average: :box, radius: 48],
            [average: :box, radius: 130]
          ] do
        sharpened = Image.unsharp_mask!(image, options)
        assert largest_difference(sharpened, full_size(image, options)) <= 2
      end
    end

    test "a narrow gaussian with a wide `:radius` gives what it gives at full size" do
      photo = Image.open!(image_path("Kip_small.jpg"), access: :random)

      for sigma <- [0.5, 1.0, 4, 11.9, 12, 13], radius <- [47, 48, 100, 400] do
        options = [sigma: sigma, radius: radius]
        sharpened = Image.unsharp_mask!(photo, options)
        assert largest_difference(sharpened, full_size(photo, options)) <= 2
      end

      {:ok, options} = Image.Options.UnsharpMask.validate_options(sigma: 2, radius: 400)
      assert options.radius == 8
    end

    test "sharpens an image opened for sequential access" do
      path = image_path("Kip_small.jpg")

      for options <- [[], [sigma: 30]] do
        sequential = Image.unsharp_mask!(Image.open!(path, access: :sequential), options)
        random = Image.unsharp_mask!(Image.open!(path, access: :random), options)
        assert Image.to_list(Image.copy_memory!(sequential)) == Image.to_list(random)
      end
    end

    test "`alpha: :keep` leaves the alpha band as it is, and the band format is kept" do
      image = Image.open!(image_path("cat.png"), access: :random)
      sharpened = Image.unsharp_mask!(image, amount: 3, alpha: :keep)

      {_, alpha} = Image.split_alpha(image)
      {_, sharpened_alpha} = Image.split_alpha(sharpened)

      assert Image.to_list(sharpened_alpha) == Image.to_list(alpha)
      assert Image.shape(sharpened) == Image.shape(image)
      assert Image.band_format(sharpened) == Image.band_format(image)
      assert Image.colorspace(sharpened) == Image.colorspace(image)
    end

    test "sharpens in linear light inside with_colorspace/3" do
      linear = fn image -> Image.unsharp_mask(image, sigma: 1.7, amount: 1) end

      assert {:ok, sharpened} = Image.with_colorspace(dot(140), :scrgb, linear)
      assert Image.colorspace(sharpened) == :srgb
      assert pixel(sharpened, 10, 10) != pixel(Image.unsharp_mask!(dot(140), sigma: 1.7), 10, 10)
    end

    test "works on an image smaller than the mask, and on one band" do
      image = Image.new!(1, 1, color: 80, bands: 1)
      assert Image.get_pixel!(Image.unsharp_mask!(image, sigma: 10), 0, 0) == [80]
    end

    test "returns an error for an invalid option" do
      invalid = [
        average: :median,
        average: nil,
        sigma: 0,
        sigma: 0.0001,
        sigma: 1.0e9,
        sigma: "1",
        radius: 0,
        radius: 1.5,
        radius: 1_000_000,
        radius: nil,
        amount: -1.0e300,
        amount: 1.0e300,
        amount: :lots,
        threshold: -0.1,
        threshold: 1.1,
        alpha: :drop,
        alpha: nil,
        unknown: 1
      ]

      for option <- invalid do
        assert {:error, %Image.Error{reason: :invalid_option, value: ^option}} =
                 Image.unsharp_mask(dot(140), [option])
      end
    end

    test "returns :invalid_argument for something that is not an image" do
      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.unsharp_mask(:not_an_image)
    end
  end

  describe "unsharp_mask!/2" do
    test "raises for an invalid option" do
      assert_raise Image.Error, fn -> Image.unsharp_mask!(dot(140), sigma: 0) end
    end
  end
end
