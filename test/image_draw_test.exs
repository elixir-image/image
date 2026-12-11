defmodule Image.Draw.Test do
  use ExUnit.Case, async: true
  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  doctest Image.Draw

  test "mutating draw a rectangle on a white image" do
    {:ok, image} = Vix.Vips.Operation.black!(500, 500, bands: 3) |> Vix.Vips.Operation.invert()

    assert {:ok, _image} =
             Image.mutate(image, fn mut_img ->
               {:ok, _} = Image.Draw.rect(mut_img, 10, 10, 100, 100, color: :green, fill: true)
             end)
  end

  test "mutating draw a circle on a white image" do
    {:ok, image} = Vix.Vips.Operation.black!(500, 500, bands: 3) |> Vix.Vips.Operation.invert()
    cx = cy = div(Image.height(image), 2)

    assert {:ok, _image} =
             Image.mutate(image, fn mut_img ->
               {:ok, _} = Image.Draw.circle(mut_img, cx, cy, 100, fill: true, color: [0, 200, 0])
             end)
  end

  test "mutating draw a line on a white image" do
    {:ok, image} = Vix.Vips.Operation.black!(500, 500, bands: 3) |> Vix.Vips.Operation.invert()

    assert {:ok, _image} =
             Image.mutate(image, fn mut_img ->
               {:ok, _} = Image.Draw.line(mut_img, 0, 0, 499, 499, color: [0, 200, 0])
             end)
  end

  test "mutating draw an image onto another image" do
    {:ok, image} = Vix.Vips.Operation.black(500, 500, bands: 4)
    {:ok, star} = Image.Shape.star(5, rotation: 90, fill_color: :green, stroke_color: :green)

    assert {:ok, _image} =
             Image.mutate(image, fn mut_img ->
               {:ok, _} = Image.Draw.image(mut_img, star, 100, 100, mode: :VIPS_COMBINE_MODE_ADD)
             end)
  end

  test "draw a line" do
    {:ok, image} = Image.new(100, 100, color: :white)
    {:ok, diagonal} = Image.Draw.line(image, 0, 0, 99, 99)

    assert_images_equal(diagonal, validate_path("draw/line.png"))
  end

  test "flood an image" do
    assert {:ok, {%Vimage{} = _image, %{left: 0, width: 1, height: 2, top: 0}}} =
             Image.new!(1, 2) |> Image.Draw.flood(0, 0, color: :white)
  end

  describe "an image that cannot be read into memory" do
    # The header reads, so the image opens, but the truncated pixel data
    # fails when it is copied into memory for drawing. vix 0.44.1 links
    # the drawing server to the caller, so this used to kill the caller.
    setup do
      whole = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))
      truncated = binary_part(whole, 0, div(byte_size(whole), 2))
      {:ok, image: Image.from_binary!(truncated, fail_on: :truncated)}
    end

    test "every drawing function returns an error", %{image: image} do
      mask = Image.new!(4, 4, color: 255, bands: 1)
      sub_image = Image.new!(4, 4, color: :green)

      for result <- [
            Image.Draw.point(image, 1, 1),
            Image.Draw.rect(image, 0, 0, 10, 10),
            Image.Draw.circle(image, 10, 10, 5),
            Image.Draw.line(image, 0, 0, 10, 10),
            Image.Draw.image(image, sub_image, 1, 1),
            Image.Draw.flood(image, 1, 1),
            Image.Draw.mask(image, mask, 1, 1),
            Image.Draw.smudge(image, 0, 0, 10, 10)
          ] do
        assert {:error, %Image.Error{operation: :copy_memory}} = result
      end
    end
  end

  describe "drawing on non-3-band images" do
    test "draws a point on a greyscale image" do
      grey = Image.new!(20, 20, color: 128) |> Image.to_colorspace!(:bw)

      assert {:ok, %Vimage{}} = Image.Draw.point(grey, 5, 5, color: :white)
    end

    test "draws a rect on a CMYK image with the correct number of bands" do
      cmyk = Image.new!(20, 20, color: :white) |> Image.to_colorspace!(:cmyk)

      assert {:ok, %Vimage{} = drawn} = Image.Draw.rect(cmyk, 2, 2, 5, 5, color: :red, fill: true)
      assert Image.bands(drawn) == Image.bands(cmyk)
    end

    test "draws a circle on an image with an alpha band" do
      rgba = Image.new!(20, 20, color: [255, 255, 255, 255])

      assert {:ok, %Vimage{} = drawn} = Image.Draw.circle(rgba, 10, 10, 5, color: :blue, fill: true)
      assert Image.bands(drawn) == 4
    end
  end
end
