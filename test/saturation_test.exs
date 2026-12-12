defmodule Image.SaturationTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.Operation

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
  end

  describe "a saturation of 0" do
    setup do
      image = Image.open!(image_path("Singapore-2016-09-5887.jpg"))

      %{image: Image.thumbnail!(image, 300)}
    end

    test "gives equal channels at 8 and 16 bits, with and without alpha", %{image: image} do
      {:ok, alpha} = Image.add_alpha(image, 128)
      eight_bits = [image, alpha]
      sixteen_bits = Enum.map(eight_bits, &Image.to_colorspace!(&1, :rgb16))

      for image <- eight_bits ++ sixteen_bits, remove_color <- removals() do
        {:ok, grey} = remove_color.(image)

        assert Image.shape(grey) == Image.shape(image)
        assert Image.band_format(grey) == Image.band_format(image)
        assert Image.colorspace(grey) == Image.colorspace(image)
        assert largest_difference(grey[0], grey[1]) == 0.0
        assert largest_difference(grey[1], grey[2]) == 0.0
      end
    end

    test "gives the grey of the lightness of each color" do
      for {color, grey} <- [{[255, 0, 0], 127}, {[0, 255, 0], 220}, {[0, 0, 255], 76}] do
        image = Image.new!(4, 4, color: color)

        assert Image.get_pixel!(Image.saturation!(image, 0.0), 0, 0) == [grey, grey, grey]
      end
    end

    test "leaves a grey as it is" do
      for value <- 0..255//15 do
        image = Image.new!(4, 4, color: [value, value, value])

        assert Image.get_pixel!(Image.saturation!(image, 0.0), 0, 0) == [value, value, value]
      end
    end

    test "still applies the brightness and lightness of modulate/2" do
      image = Image.new!(4, 4, color: [100, 100, 100])
      {:ok, darker} = Image.modulate(image, saturation: 0.0, brightness: 0.5)
      {:ok, lighter} = Image.modulate(image, saturation: 0.0, lightness: 20.0)

      assert [value, value, value] = Image.get_pixel!(darker, 0, 0)
      assert value < 100
      assert [value, value, value] = Image.get_pixel!(lighter, 0, 0)
      assert value > 100
    end
  end

  defp removals do
    [
      &Image.saturation(&1, 0.0),
      &Image.saturation(&1, 0),
      &Image.modulate(&1, saturation: 0.0, brightness: 1.2, hue: 40)
    ]
  end

  defp largest_difference(first, second) do
    {:ok, difference} = Operation.subtract(first, second)
    {:ok, difference} = Operation.abs(difference)
    {:ok, {largest, _options}} = Operation.max(difference)
    largest
  end
end
