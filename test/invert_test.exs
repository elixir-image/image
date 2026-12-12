defmodule Image.InvertTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "invert/1 and invert!/1" do
    test "inverts pixel values" do
      image = Image.new!(10, 10, color: [10, 100, 200])

      assert {:ok, inverted} = Image.invert(image)
      assert Image.get_pixel!(inverted, 5, 5) == [245, 155, 55]
    end

    test "inverting twice returns the original values" do
      image = Image.new!(10, 10, color: [10, 100, 200])

      {:ok, inverted} = Image.invert(image)
      {:ok, restored} = Image.invert(inverted)

      assert Image.get_pixel!(restored, 5, 5) == [10, 100, 200]
    end

    test "invert!/1 returns an image" do
      image = Image.new!(10, 10, color: [10, 100, 200])

      assert %Vimage{} = Image.invert!(image)
    end
  end
end
