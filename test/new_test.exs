defmodule Image.NewTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "Image.new/2 and Image.new/3" do
    test "creates a black image of the requested dimensions" do
      assert {:ok, %Vimage{} = image} = Image.new(10, 12)
      assert Image.shape(image) == {10, 12, 3}
      assert Image.get_pixel!(image, 5, 5) == [0, 0, 0]
    end

    test "creates an image with a named color" do
      assert {:ok, %Vimage{} = image} = Image.new(10, 10, color: :misty_rose)
      assert Image.get_pixel!(image, 5, 5) == [255, 228, 225]
    end

    test "creates an image with the requested bands" do
      assert {:ok, %Vimage{} = image} = Image.new(10, 10, color: [0, 255, 0, 255], bands: 4)
      assert Image.shape(image) == {10, 10, 4}
    end

    test "creates an image with a requested format" do
      assert {:ok, %Vimage{} = image} = Image.new(4, 4, format: {:f, 32})
      assert Image.band_format(image) == {:f, 32}
    end

    test "returns an error for an unknown color" do
      assert {:error, _reason} = Image.new(10, 10, color: :bogus_color)
    end

    test "new/1 creates a same-shaped black image from another image" do
      base = Image.new!(8, 9, color: :red, bands: 3)
      assert {:ok, %Vimage{} = image} = Image.new(base)
      assert Image.shape(image) == {8, 9, 3}
      assert Image.get_pixel!(image, 4, 4) == [0, 0, 0]
    end

    test "new/2 creates a same-shaped image with a color from another image" do
      base = Image.new!(8, 9)
      assert {:ok, %Vimage{} = image} = Image.new(base, color: :blue)
      assert Image.get_pixel!(image, 4, 4) == [0, 0, 255]
    end

    test "new!/1, new!/2 and new!/3 return images" do
      base = Image.new!(5, 5)
      assert %Vimage{} = Image.new!(base)
      assert %Vimage{} = Image.new!(base, color: :green)
      assert %Vimage{} = Image.new!(5, 5, color: :green)
    end

    test "new!/2 with an invalid color raises" do
      image = Image.new!(5, 5, color: :white)

      assert_raise Image.Error, fn ->
        Image.new!(image, color: :not_a_color_name)
      end
    end

    test "new!/3 with an invalid color raises" do
      assert_raise Image.Error, fn ->
        Image.new!(5, 5, color: :not_a_color_name)
      end
    end
  end
end
