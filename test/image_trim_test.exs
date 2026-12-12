defmodule Image.Trim.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  test "trimming to alpha" do
    image_path = image_path("penguin_with_alpha.png")
    validate_path = validate_path("penguin_trimmed_to_alpha.png")

    {:ok, image} = Image.open(image_path)
    {:ok, trimmed} = Image.trim(image, background: :alpha)

    # Image.write! trimmed, validate_path

    assert Image.shape(trimmed) == {386, 385, 4}
    assert_images_equal(trimmed, validate_path)
  end

  describe "trim/2 and trim!/2" do
    setup do
      inner = Image.new!(20, 20, color: :white)
      {:ok, framed} = Image.embed(inner, 60, 60, background: :black)

      {:ok, image: framed}
    end

    test "trims to the non-background bounding box", %{image: image} do
      assert {:ok, trimmed} = Image.trim(image, background: :black)
      assert Image.width(trimmed) == 20
      assert Image.height(trimmed) == 20
    end

    test "returns an error when there is nothing to trim" do
      flat = Image.new!(30, 30, color: :black)

      assert {:error, %Image.Error{}} = Image.trim(flat, background: :black)
    end

    test "trim!/2 returns an image", %{image: image} do
      trimmed = Image.trim!(image, background: :black)
      assert Image.shape(trimmed) == {20, 20, 3}
    end

    test "trim!/2 raises when there is nothing to trim" do
      flat = Image.new!(30, 30, color: :black)

      assert_raise Image.Error, fn ->
        Image.trim!(flat, background: :black)
      end
    end
  end

  describe "find_trim/2" do
    test "returns the bounding box of the non-background area" do
      inner = Image.new!(20, 20, color: :white)
      {:ok, framed} = Image.embed(inner, 60, 60, background: :black)

      assert {:ok, {left, top, width, height}} = Image.find_trim(framed, background: :black)
      assert left == 20
      assert top == 20
      assert width == 20
      assert height == 20
    end
  end
end
