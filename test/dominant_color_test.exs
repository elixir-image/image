defmodule Image.DominantColorTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  describe "dominant_color/2 with the histogram method" do
    test "reports black for an opaque black image with an alpha band" do
      # Regression: the black-bin correction subtracted the transparent-pixel
      # count with min/2 instead of max/2, so a genuinely black RGBA image
      # could never report black as its dominant color.
      image = Image.new!(10, 10, color: [0, 0, 0, 255])

      assert {:ok, [r, g, b]} = Image.dominant_color(image)
      assert r < 16 and g < 16 and b < 16
    end

    test "matches the non-alpha result for the same black image" do
      with_alpha = Image.new!(10, 10, color: [0, 0, 0, 255])
      without_alpha = Image.new!(10, 10, color: [0, 0, 0])

      assert Image.dominant_color(with_alpha) == Image.dominant_color(without_alpha)
    end

    test "excludes fully transparent pixels from the dominant color" do
      transparent = Image.new!(20, 20, color: [0, 0, 0, 0])
      red = Image.new!(10, 10, color: [255, 0, 0, 255])
      {:ok, composed} = Image.compose(transparent, red, x: 0, y: 0)

      assert {:ok, [r, g, b]} = Image.dominant_color(composed)
      assert r > 200 and g < 16 and b < 16
    end
  end

  describe "dominant_color/2" do
    test "histogram bins strategy on a synthetic image" do
      image = Image.new!(20, 20, color: [250, 5, 5])

      assert {:ok, [red, green, blue]} = Image.dominant_color(image)
      assert red > 200
      assert green < 50
      assert blue < 50
    end

    test "histogram strategy with a custom bin count" do
      image = Image.new!(20, 20, color: [5, 250, 5])

      assert {:ok, [red, green, blue]} = Image.dominant_color(image, bins: 64)
      assert green > 200
      assert red < 50
      assert blue < 50
    end

    test "dominant_color!/2 returns a color" do
      image = Image.new!(20, 20, color: [5, 5, 250])

      assert [_red, _green, blue] = Image.dominant_color!(image)
      assert blue > 200
    end
  end

  describe "an image whose pixels cannot be read" do
    test "dominant_color/2 returns an error" do
      broken = broken_image()
      broken_alpha = Image.add_alpha!(broken, :opaque)

      assert {:error, %Image.Error{}} = Image.dominant_color(broken)
      assert {:error, %Image.Error{}} = Image.dominant_color(broken_alpha)
      assert {:error, %Image.Error{}} = Image.dominant_color(broken_alpha, method: :imagequant)
    end
  end
end
