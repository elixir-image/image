defmodule Image.ComplexTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "Image.Complex.polar/1 and rectangular/1" do
    test "polar of a four band image returns a float image" do
      rgba = Image.new!(4, 4, color: [10, 20, 30, 40])

      assert {:ok, %Vimage{} = polar} = Image.Complex.polar(rgba)
      assert Image.bands(polar) == 4
      assert Vimage.format(polar) == :VIPS_FORMAT_FLOAT

      [amplitude, angle, amplitude_2, angle_2] = Image.get_pixel!(polar, 0, 0)
      assert_in_delta amplitude, :math.sqrt(10 * 10 + 20 * 20), 0.001
      assert_in_delta angle, :math.atan2(20, 10) * 180 / :math.pi(), 0.001
      assert_in_delta amplitude_2, :math.sqrt(30 * 30 + 40 * 40), 0.001
      assert_in_delta angle_2, :math.atan2(40, 30) * 180 / :math.pi(), 0.001
    end

    test "rectangular reverses polar" do
      rgba = Image.new!(4, 4, color: [10, 20, 30, 40])

      assert {:ok, polar} = Image.Complex.polar(rgba)
      assert {:ok, rectangular} = Image.Complex.rectangular(polar)

      [b1, b2, b3, b4] = Image.get_pixel!(rectangular, 0, 0)
      assert_in_delta b1, 10.0, 0.001
      assert_in_delta b2, 20.0, 0.001
      assert_in_delta b3, 30.0, 0.001
      assert_in_delta b4, 40.0, 0.001
    end

    test "a double format image converts through the double complex format" do
      double =
        Image.new!(4, 4, color: [10, 20])
        |> Vix.Vips.Operation.cast!(:VIPS_FORMAT_DOUBLE)

      assert {:ok, %Vimage{} = polar} = Image.Complex.polar(double)
      assert Vimage.format(polar) == :VIPS_FORMAT_DOUBLE
      assert Image.bands(polar) == 2
    end

    test "polar of an image with an odd number of bands is an error" do
      rgb = Image.new!(4, 4, color: :white)

      assert {:error,
              %Image.Error{
                reason: :wrong_band_count,
                value: 3,
                message: "Not an even number of bands. Found: 3"
              }} =
               Image.Complex.polar(rgb)
    end

    test "rectangular of an image with an odd number of bands is an error" do
      rgb = Image.new!(4, 4, color: :white)

      assert {:error,
              %Image.Error{
                reason: :wrong_band_count,
                value: 3,
                message: "Not an even number of bands. Found: 3"
              }} =
               Image.Complex.rectangular(rgb)
    end

    test "polar!/1 returns the image or raises" do
      rgba = Image.new!(4, 4, color: [10, 20, 30, 40])
      assert %Vimage{} = Image.Complex.polar!(rgba)

      assert_raise Image.Error, fn ->
        Image.Complex.polar!(Image.new!(4, 4, color: :white))
      end
    end

    test "rectangular!/1 returns the image or raises" do
      rgba = Image.new!(4, 4, color: [10, 20, 30, 40])
      assert %Vimage{} = Image.Complex.rectangular!(rgba)

      assert_raise Image.Error, fn ->
        Image.Complex.rectangular!(Image.new!(4, 4, color: :white))
      end
    end
  end
end
