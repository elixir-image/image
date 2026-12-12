defmodule Image.HistogramTest do
  use ExUnit.Case, async: true

  doctest Image.Histogram

  describe "as_svg!/2, as_image/2 and as_image!/2" do
    setup do
      {:ok, image} = Image.new(8, 8, color: :red)
      {:ok, image: image}
    end

    test "as_svg! returns an svg string", %{image: image} do
      svg = Image.Histogram.as_svg!(image, width: 100, height: 100)
      assert is_binary(svg)
      assert svg =~ "<svg"
      assert svg =~ "100px"
    end

    test "as_svg! raises on invalid options", %{image: image} do
      assert_raise Image.Error, fn ->
        Image.Histogram.as_svg!(image, width: -1)
      end
    end

    test "as_image returns an image", %{image: image} do
      assert {:ok, %Vix.Vips.Image{} = histogram} =
               Image.Histogram.as_image(image, width: 50, height: 50)

      assert Image.width(histogram) == 50
    end

    test "as_image returns an error on invalid options", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.Histogram.as_image(image, width: -1)
    end

    test "as_image! returns an image", %{image: image} do
      assert %Vix.Vips.Image{} = Image.Histogram.as_image!(image, width: 50, height: 50)
    end

    test "as_image! with invalid options raises", %{image: image} do
      assert_raise Image.Error, fn -> Image.Histogram.as_image!(image, width: -1) end
    end
  end

  describe "Image.histogram/1" do
    test "returns a 256x1 histogram with the same bands as the image" do
      image = Image.new!(3, 3, color: [0, 128, 0])

      assert {:ok, histogram} = Image.histogram(image)
      assert Image.shape(histogram) == {256, 1, 3}
    end

    test "counts pixels per band value" do
      image = Image.new!(3, 3, color: [0, 128, 0])
      {:ok, histogram} = Image.histogram(image)

      # All nine pixels are 0 in the red and blue bands and 128
      # in the green band.
      assert Image.get_pixel!(histogram, 0, 0) == [9, 0, 9]
      assert Image.get_pixel!(histogram, 128, 0) == [0, 9, 0]
    end
  end
end
