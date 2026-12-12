defmodule Image.PixelateTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  describe "pixelate/2 and pixelate!/2" do
    test "pixelate/1 with the default scale" do
      image = Image.open!(image_path("Kip_small.jpg"))
      assert {:ok, %Vimage{}} = Image.pixelate(image)
    end

    test "pixelate!/2" do
      image = Image.open!(image_path("Kip_small.jpg"))
      assert %Vimage{} = Image.pixelate!(image)
      assert %Vimage{} = Image.pixelate!(image, 0.1)
    end
  end
end
