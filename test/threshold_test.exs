defmodule Image.ThresholdTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  setup_all do
    {:ok, photo: Image.open!(image_path("Kip_small.jpg"))}
  end

  describe "threshold/2" do
    test "gives one 8-bit band of black and white from any color space and depth", %{
      photo: photo
    } do
      for colorspace <- [:srgb, :rgb16, :grey16, :cmyk, :lab, :scrgb] do
        {:ok, image} = Image.to_colorspace(photo, colorspace)

        assert {:ok, bitonal} = Image.threshold(image)
        assert Image.shape(bitonal) == {300, 328, 1}
        assert Vimage.format(bitonal) == :VIPS_FORMAT_UCHAR
        assert Image.colorspace(bitonal) == :bw
        assert values(bitonal) == [0, 255], inspect(colorspace)
      end
    end

    test "is white where the grey is at least the level" do
      image = Image.new!(1, 1, color: [146, 146, 146])

      assert Image.get_pixel!(Image.threshold!(image, 146), 0, 0) == [255]
      assert Image.get_pixel!(Image.threshold!(image, 147), 0, 0) == [0]
      assert Image.get_pixel!(Image.threshold!(image, 0), 0, 0) == [255]
    end

    test "keeps an alpha band as 8 bits", %{photo: photo} do
      {:ok, rgb16} = Image.to_colorspace(photo, :rgb16)
      translucent = Image.new!(4, 4, color: [0, 0, 0, 128])

      assert {:ok, bitonal} = Image.threshold(Image.add_alpha!(rgb16, :opaque))
      assert Image.bands(bitonal) == 2
      assert Image.get_pixel!(bitonal, 0, 0) |> List.last() == 255

      assert Image.get_pixel!(Image.threshold!(translucent), 0, 0) == [0, 128]
    end

    test "keeps every page, and removes the gain map" do
      gif = Image.open!(image_path("animated.gif"), pages: :all)
      assert Image.pages(Image.threshold!(gif)) == Image.pages(gif)

      photo = Image.open!(image_path("gain_map.jpg"))
      refute Image.GainMap.gain_map?(Image.threshold!(photo))
    end

    test "returns an error for a level that is not an integer in 0..255", %{photo: photo} do
      for level <- [-1, 256, 12.5, "128", nil] do
        assert {:error, %Image.Error{reason: :invalid_argument, operation: :threshold}} =
                 Image.threshold(photo, level)
      end

      assert_raise Image.Error, fn -> Image.threshold!(photo, 256) end
    end
  end

  defp values(image) do
    {:ok, histogram} = Vix.Vips.Operation.hist_find(image)
    {:ok, counts} = Vimage.to_list(histogram)

    for {count, value} <- Enum.with_index(List.flatten(counts)), count > 0 do
      value
    end
  end
end
