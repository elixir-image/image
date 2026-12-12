defmodule Image.UnsharpMaskTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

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

    test "an amount of 0 changes nothing" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)
      assert Image.to_list(Image.unsharp_mask!(image, amount: 0)) == Image.to_list(image)
    end

    test "clips at the ends of the range instead of wrapping" do
      assert pixel(Image.unsharp_mask!(dot(250), amount: 50), 10, 10) == 255
      assert pixel(Image.unsharp_mask!(dot(5), amount: 50), 10, 10) == 0
    end

    test "leaves the alpha band as it is, and keeps the band format" do
      image = Image.open!(image_path("cat.png"), access: :random)
      sharpened = Image.unsharp_mask!(image, amount: 3)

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
        amount: -1,
        amount: 1.0e300,
        amount: :lots,
        threshold: -0.1,
        threshold: 1.1,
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
