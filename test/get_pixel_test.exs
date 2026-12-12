defmodule Image.GetPixelTest do
  use ExUnit.Case, async: true

  describe "get_pixel/3 and get_pixel!/3" do
    test "returns the pixel at a location" do
      image = Image.new!(10, 10, color: [255, 0, 0])

      assert {:ok, [255, 0, 0]} = Image.get_pixel(image, 5, 5)
    end

    test "unsigned band format values are rounded to integers" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, [10, 20, 30]} = Image.get_pixel(image, 0, 0)
    end

    test "float image pixels are returned as floats" do
      image = Image.new!(10, 10, color: [255, 0, 0])
      {:ok, float_image} = Image.cast(image, {:f, 32})

      assert {:ok, [red, green, blue]} = Image.get_pixel(float_image, 5, 5)
      assert is_float(red) and is_float(green) and is_float(blue)
    end

    test "returns an error for an out of bounds location" do
      image = Image.new!(10, 10, color: :white)

      assert {:error, %Image.Error{}} = Image.get_pixel(image, 100, 100)
    end

    test "get_pixel!/3 returns the pixel" do
      image = Image.new!(10, 10, color: [0, 255, 0])

      assert Image.get_pixel!(image, 3, 3) == [0, 255, 0]
    end

    test "get_pixel!/3 raises for an out of bounds location" do
      image = Image.new!(10, 10, color: :white)

      assert_raise Image.Error, fn ->
        Image.get_pixel!(image, 100, 100)
      end
    end
  end

  describe "get_pixel/3 outside the image" do
    test "returns :invalid_argument, and the bang variant raises" do
      image = Image.new!(20, 20, color: :red)

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :getpoint}} =
               Image.get_pixel(image, -1, 2)

      assert_raise Image.Error, ~r/Invalid argument to getpoint/, fn ->
        Image.get_pixel!(image, -1, 2)
      end
    end
  end
end
