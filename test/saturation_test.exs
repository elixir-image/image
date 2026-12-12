defmodule Image.SaturationTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "saturation/2 and saturation!/2" do
    test "desaturating moves channels towards each other" do
      image = Image.new!(10, 10, color: [200, 50, 50])

      assert {:ok, desaturated} = Image.saturation(image, 0.1)
      [red, green, _blue] = Image.get_pixel!(desaturated, 5, 5)
      assert abs(red - green) < 150
    end

    test "increasing saturation preserves shape" do
      image = Image.new!(10, 10, color: [200, 50, 50])

      assert {:ok, saturated} = Image.saturation(image, 1.5)
      assert Image.shape(saturated) == {10, 10, 3}
    end

    test "saturation!/2 returns an image" do
      image = Image.new!(10, 10, color: [200, 50, 50])

      assert %Vimage{} = Image.saturation!(image, 1.5)
    end

    test "adjusts the colour of an image with an alpha band and keeps its alpha" do
      image = Image.new!(10, 10, color: [200, 50, 50, 128])

      assert {:ok, desaturated} = Image.saturation(image, 0.1)
      assert Image.shape(desaturated) == {10, 10, 4}

      [red, green, _blue, alpha] = Image.get_pixel!(desaturated, 5, 5)
      assert abs(red - green) < 150
      assert alpha == 128
    end

    test "accepts greyscale and 16-bit images with an alpha band" do
      rgba = Image.new!(10, 10, color: [200, 50, 50, 128])
      grey_alpha = Image.to_colorspace!(rgba, :bw)
      rgb16_alpha = Image.to_colorspace!(rgba, :rgb16)

      for image <- [grey_alpha, rgb16_alpha] do
        assert {:ok, saturated} = Image.saturation(image, 1.5)
        assert Image.shape(saturated) == Image.shape(image)
        assert Image.has_alpha?(saturated)
      end
    end

    test "enhance/2, which saturates, accepts an image with an alpha band" do
      image = Image.new!(10, 10, color: [200, 50, 50, 128])

      assert {:ok, enhanced} = Image.enhance(image)
      assert Image.shape(enhanced) == {10, 10, 4}
    end
  end
end
