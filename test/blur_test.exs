defmodule Image.BlurTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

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

    test "feather/2 takes it too" do
      image = Image.new!(50, 50, color: [0, 0, 255, 255])
      assert {:ok, feathered} = Image.feather(image, sigma: 2.0, precision: :float)
      assert Image.band_format(feathered) == {:u, 8}
      assert Image.shape(feathered) == {50, 50, 4}
    end
  end
end
