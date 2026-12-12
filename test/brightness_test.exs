defmodule Image.BrightnessTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "brightness/2 and brightness!/2" do
    test "increases brightness" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, brightened} = Image.brightness(image, 1.5)
      [red, green, blue] = Image.get_pixel!(brightened, 5, 5)
      assert red > 100 and green > 100 and blue > 100
    end

    test "decreases brightness" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, darkened} = Image.brightness(image, 0.5)
      [red, green, blue] = Image.get_pixel!(darkened, 5, 5)
      assert red < 100 and green < 100 and blue < 100
    end

    test "brightness of 1.0 leaves the image close to unchanged" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, adjusted} = Image.brightness(image, 1.0)
      [red, _green, _blue] = Image.get_pixel!(adjusted, 5, 5)
      assert_in_delta red, 100, 2
    end

    test "brightness!/2 returns an image" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert %Vimage{} = Image.brightness!(image, 1.5)
    end
  end
end
