defmodule Image.BlurTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.Operation

  defp largest_difference(left, right) do
    {:ok, difference} = Operation.subtract(left, right)
    {:ok, size} = Operation.abs(difference)
    {:ok, {largest, _}} = Operation.max(size)
    largest
  end

  # A white pixel on black, blurred, is the mask itself.
  defp impulse(options) do
    21
    |> Image.new!(21, color: :black)
    |> Image.Draw.point!(10, 10, color: :white)
    |> Image.blur!(options)
  end

  defp gaussian_weight(sigma, distance) do
    weights = for x <- -10..10, do: :math.exp(-x * x / (2 * sigma * sigma))
    :math.exp(-distance * distance / (2 * sigma * sigma)) / Enum.sum(weights)
  end

  describe "blur/2 and blur!/2" do
    test "blur!/2 with default options" do
      image = Image.new!(8, 8, color: :red)
      assert %Vimage{} = Image.blur!(image)
    end
  end

  describe "blur/2 of an image with an alpha band" do
    # An opaque red square on transparent pixels that hide `hidden`.
    defp red_square(hidden) do
      40
      |> Image.new!(40, color: hidden ++ [0], bands: 4)
      |> Image.Draw.rect!(10, 10, 20, 20, color: [200, 0, 0, 255])
    end

    defp on(image, background) do
      Image.flatten!(image, background: background)
    end

    test "does not show the color that transparent pixels hide" do
      for options <- [[sigma: 3], [sigma: 3, precision: :float], [sigma: 9, precision: :float]] do
        black = Image.blur!(red_square([0, 0, 0]), options)
        green = Image.blur!(red_square([0, 255, 0]), options)

        assert Image.to_list(black) == Image.to_list(green)

        # Wherever something shows, it is the red of the square.
        for x <- 0..39 do
          [red, green, blue, alpha] = Image.get_pixel!(black, x, 20)
          assert {green, blue} == {0, 0}
          assert alpha < 10 or abs(red - 200) < 10
        end
      end
    end

    test "gives what blurring the image on an opaque background gives" do
      cat = Image.open!(image_path("cat.png"), access: :random)

      for background <- [[255, 255, 255], [0, 0, 0], [0, 90, 200]],
          options <- [[sigma: 4], [sigma: 4, precision: :float, min_amplitude: 0.01]] do
        blurred_then_flat = cat |> Image.blur!(options) |> on(background)
        flat_then_blurred = cat |> on(background) |> Image.blur!(options)

        assert largest_difference(blurred_then_flat, flat_then_blurred) <= 4
      end
    end

    test "leaves the pixels of an opaque image as a blur without alpha does" do
      photo = Image.open!(image_path("Kip_small.jpg"), access: :random)
      opaque = Image.add_alpha!(photo, :opaque)

      for options <- [[], [sigma: 1.5], [sigma: 20], [sigma: 2, precision: :float]] do
        {colors, alpha} = opaque |> Image.blur!(options) |> Image.split_alpha()

        assert Image.to_list(colors) == Image.to_list(Image.blur!(photo, options))
        assert Image.to_list(alpha) == Image.to_list(elem(Image.split_alpha(opaque), 1))
      end
    end

    # The operations of 30 calls stop the VM when they are all pending.
    test "can be repeated" do
      image = Image.rounded!(Image.new!(64, 64, color: [200, 50, 90]))
      blurred = Enum.reduce(1..30, image, fn _index, image -> Image.blur!(image) end)

      assert {:ok, _png} = Image.write(blurred, :memory, suffix: ".png")
    end

    test "leaves an image that can be read only once to be used again" do
      thumbnail = Image.thumbnail!(image_path("cat.png"), 300)
      blurred = Image.blur!(thumbnail)

      composed = Image.compose!(blurred, thumbnail)

      assert {:ok, _png} = Image.write(composed, :memory, suffix: ".png")
    end

    test "keeps the shape, format and color space" do
      for colorspace <- [:srgb, :bw, :rgb16, :scrgb, :lab],
          precision <- [:integer, :float] do
        image = Image.to_colorspace!(red_square([0, 0, 0]), colorspace)
        blurred = Image.blur!(image, sigma: 2, precision: precision)

        assert Image.shape(blurred) == Image.shape(image)
        assert Image.band_format(blurred) == Image.band_format(image)
        assert Image.colorspace(blurred) == colorspace
      end
    end
  end

  describe "blur/2 with :precision" do
    test ":float spreads a pixel by the gaussian of :sigma" do
      for sigma <- [0.5, 1.0, 2.0] do
        blurred = impulse(sigma: sigma, precision: :float, min_amplitude: 0.001)

        for distance <- 0..3 do
          expected = 255 * gaussian_weight(sigma, 0) * gaussian_weight(sigma, distance)
          [value | _] = Image.get_pixel!(blurred, 10 + distance, 10)
          assert_in_delta value, expected, 1.0
        end
      end
    end

    test ":integer, the default, is coarser at a small :sigma" do
      options = [sigma: 0.5, min_amplitude: 0.001]
      expected = 255 * gaussian_weight(0.5, 0) * gaussian_weight(0.5, 0)

      assert Image.to_list(impulse(options)) ==
               Image.to_list(impulse([precision: :integer] ++ options))

      [value | _] = Image.get_pixel!(impulse(options), 10, 10)
      assert abs(value - expected) > 5
    end

    test ":float keeps the band format, and rounds to the nearest level" do
      for format <- [{:u, 8}, {:u, 16}, {:f, 32}] do
        image = 12 |> Image.new!(12, color: [100, 101, 102]) |> Image.cast!(format)
        blurred = Image.blur!(image, sigma: 1.3, precision: :float)

        assert Image.band_format(blurred) == format
        assert blurred |> Image.get_pixel!(6, 6) |> Enum.map(&round/1) == [100, 101, 102]
      end
    end

    # From a sigma of 8 the blur is computed on a reduced image. libvips at
    # full size is the reference.
    test "a strong :float blur matches one computed at full size, edges included" do
      photo = Image.open!(image_path("Kip_small.jpg"), access: :random)

      blocks =
        201
        |> Image.new!(133, color: :black)
        |> Image.Draw.rect!(0, 0, 40, 133, color: :white)
        |> Image.Draw.rect!(150, 90, 51, 43, color: :white)

      strip = Image.crop!(photo, 0, 10, Image.width(photo), 5)

      for image <- [photo, blocks, strip, Image.to_colorspace!(blocks, :scrgb)],
          sigma <- [7.9, 8, 11.3, 25, 60],
          min_amplitude <- [0.01, 0.05, 0.06, 0.2] do
        options = [sigma: sigma, precision: :float, min_amplitude: min_amplitude]
        blurred = Image.blur!(image, options)

        {:ok, reference} =
          Operation.gaussblur(image, sigma,
            "min-ampl": min_amplitude,
            precision: :VIPS_PRECISION_FLOAT
          )

        {_, white} = Image.range(image)

        assert Image.shape(blurred) == Image.shape(image)
        assert Image.band_format(blurred) == Image.band_format(image)
        assert largest_difference(blurred, reference) / white * 255 < 1.6
      end
    end

    test "a strong :float blur reads an image opened for sequential access" do
      path = image_path("Kip_small.jpg")
      options = [sigma: 30, precision: :float, min_amplitude: 0.01]

      assert path
             |> Image.open!(access: :sequential)
             |> Image.blur!(options)
             |> Image.to_list() ==
               path |> Image.open!(access: :random) |> Image.blur!(options) |> Image.to_list()
    end

    test "a strong :float blur of one pixel is that pixel" do
      image = Image.new!(1, 1, color: [10, 20, 30])

      blurred = Image.blur!(image, sigma: 1000, precision: :float, min_amplitude: 0.01)

      assert Image.get_pixel!(blurred, 0, 0) == [10, 20, 30]
    end

    test "a :float :sigma over 1000 is an error" do
      image = Image.new!(4, 4, color: :red)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:sigma, 1001}}} =
               Image.blur(image, sigma: 1001, precision: :float)

      assert {:error, %Image.Error{operation: :feather}} =
               Image.feather(image, sigma: 1.0e300, precision: :float)
    end

    test "feather/2 takes it too" do
      image = Image.new!(50, 50, color: [0, 0, 255, 255])
      assert {:ok, feathered} = Image.feather(image, sigma: 2.0, precision: :float)
      assert Image.band_format(feathered) == {:u, 8}
      assert Image.shape(feathered) == {50, 50, 4}
    end
  end
end
