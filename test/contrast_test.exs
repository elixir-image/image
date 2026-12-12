defmodule Image.ContrastTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "contrast/2 and contrast!/2" do
    test "increases contrast" do
      dark = Image.new!(10, 10, color: [50, 50, 50])

      assert {:ok, contrasted} = Image.contrast(dark, 1.5)
      [red, _green, _blue] = Image.get_pixel!(contrasted, 5, 5)
      # Dark tones get darker when contrast increases
      assert red < 50
    end

    test "decreases contrast" do
      dark = Image.new!(10, 10, color: [50, 50, 50])

      assert {:ok, contrasted} = Image.contrast(dark, 0.5)
      [red, _green, _blue] = Image.get_pixel!(contrasted, 5, 5)
      # Dark tones move towards the middle when contrast decreases
      assert red > 50
    end

    test "an invalid contrast value returns an error" do
      image = Image.new!(10, 10, color: :white)

      assert {:error, %Image.Error{reason: :invalid_argument, value: -1.0, message: message}} =
               Image.contrast(image, -1.0)

      assert message =~ "Invalid contrast"
    end

    test "contrast!/2 raises for an invalid contrast value" do
      image = Image.new!(10, 10, color: :white)

      assert_raise Image.Error, ~r/Invalid contrast/, fn ->
        Image.contrast!(image, -1.0)
      end
    end

    test "contrast!/2 returns an image" do
      image = Image.new!(10, 10, color: [50, 50, 50])

      assert %Vimage{} = Image.contrast!(image, 1.2)
    end
  end
end
