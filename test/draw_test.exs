defmodule Image.DrawTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Image.Draw
  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.MutableImage

  doctest Image.Draw

  defp white_image do
    Image.new!(20, 20, color: :white)
  end

  defp bw_mask do
    Image.new!(10, 10, color: 255) |> Image.to_colorspace!(:bw)
  end

  defp rgb_image do
    Image.new!(20, 20, color: [10, 20, 30])
  end

  test "drawing on a drawn image leaves it unchanged" do
    {:ok, first} = Draw.rect(white_image(), 0, 0, 5, 5, color: :red)
    {:ok, second} = Draw.rect(first, 10, 10, 5, 5, color: :blue)

    assert Image.get_pixel!(first, 12, 12) == [255, 255, 255]
    assert Image.get_pixel!(second, 12, 12) == [0, 0, 255]
    assert Image.get_pixel!(second, 2, 2) == [255, 0, 0]
  end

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

  describe "Image.Draw.image/5 options" do
    setup do
      %{
        base: Image.new!(20, 20, color: [100, 100, 100]),
        sub_image: Image.new!(5, 5, color: [50, 0, 0])
      }
    end

    test ":mode :set replaces and :add adds to the image's pixels", context do
      %{base: base, sub_image: sub_image} = context

      assert {:ok, set} = Image.Draw.image(base, sub_image, 2, 2, mode: :set)
      assert Image.get_pixel!(set, 3, 3) == [50, 0, 0]

      assert {:ok, added} = Image.Draw.image(base, sub_image, 2, 2, mode: :add)
      assert Image.get_pixel!(added, 3, 3) == [150, 100, 100]
    end

    test "an unknown :mode, or :color, is an error", context do
      %{base: base, sub_image: sub_image} = context

      assert {:error, %Image.Error{reason: :unknown_combine_mode}} =
               Image.Draw.image(base, sub_image, 2, 2, mode: :last)

      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.Draw.image(base, sub_image, 2, 2, color: :red)
    end
  end

  describe "point/4" do
    test "draws a point on an image" do
      assert {:ok, %Vimage{} = drawn} = Draw.point(white_image(), 5, 5, color: :red)
      assert Image.get_pixel!(drawn, 5, 5) == [255, 0, 0]
      assert Image.get_pixel!(drawn, 6, 6) == [255, 255, 255]
    end

    test "adds an alpha band to the color for an image with alpha" do
      rgba = Image.new!(20, 20, color: [255, 255, 255, 255])

      assert {:ok, %Vimage{} = drawn} = Draw.point(rgba, 5, 5, color: :red)
      assert Image.get_pixel!(drawn, 5, 5) == [255, 0, 0, 255]
    end

    test "returns an error for an invalid option" do
      assert {:error,
              %Image.Error{message: "Invalid option or option value for draw_point: bogus: true"}} =
               Draw.point(white_image(), 1, 1, bogus: true)
    end

    test "returns an error for an unknown color" do
      assert {:error, _reason} = Draw.point(white_image(), 1, 1, color: :not_a_color)
    end

    test "point!/4 returns the image or raises" do
      drawn = Draw.point!(white_image(), 0, 0, color: :black)
      assert Image.get_pixel!(drawn, 0, 0) == [0, 0, 0]

      assert_raise Image.Error, fn ->
        Draw.point!(white_image(), 0, 0, color: :not_a_color)
      end
    end
  end

  describe "rect/6" do
    test "draws a filled rectangle" do
      assert {:ok, %Vimage{} = drawn} = Draw.rect(white_image(), 4, 4, 10, 10, color: :red)
      assert Image.get_pixel!(drawn, 8, 8) == [255, 0, 0]
      assert Image.get_pixel!(drawn, 1, 1) == [255, 255, 255]
    end

    test "draws an unfilled rectangle with a wide stroke" do
      assert {:ok, %Vimage{} = drawn} =
               Draw.rect(white_image(), 2, 2, 10, 10, color: :red, fill: false, stroke_width: 2)

      assert Image.get_pixel!(drawn, 3, 3) == [255, 0, 0]
      assert Image.get_pixel!(drawn, 7, 7) == [255, 255, 255]
    end

    test "returns an error for an invalid option" do
      assert {:error,
              %Image.Error{message: "Invalid option or option value for draw_rect: bogus: 1"}} =
               Draw.rect(white_image(), 1, 1, 2, 2, bogus: 1)
    end

    test "rect!/6 returns the image or raises" do
      drawn = Draw.rect!(white_image(), 4, 4, 10, 10, color: :blue)
      assert Image.get_pixel!(drawn, 8, 8) == [0, 0, 255]

      assert_raise Image.Error, fn ->
        Draw.rect!(white_image(), 4, 4, 10, 10, color: :not_a_color)
      end
    end
  end

  describe "circle/5" do
    test "draws a filled circle" do
      assert {:ok, %Vimage{} = drawn} = Draw.circle(white_image(), 10, 10, 5, color: :red)
      assert Image.get_pixel!(drawn, 10, 10) == [255, 0, 0]
      assert Image.get_pixel!(drawn, 0, 0) == [255, 255, 255]
    end

    test "draws an unfilled circle with a stroke width of 2" do
      assert {:ok, %Vimage{} = drawn} =
               Draw.circle(white_image(), 10, 10, 6, color: :blue, fill: false, stroke_width: 2)

      assert Image.get_pixel!(drawn, 10, 4) == [0, 0, 255]
      assert Image.get_pixel!(drawn, 10, 10) == [255, 255, 255]
    end

    test "draws an unfilled circle with a stroke width of 3" do
      assert {:ok, %Vimage{} = drawn} =
               Draw.circle(white_image(), 10, 10, 7, color: :blue, fill: false, stroke_width: 3)

      assert Image.get_pixel!(drawn, 10, 3) == [0, 0, 255]
      assert Image.get_pixel!(drawn, 10, 10) == [255, 255, 255]
    end

    test "returns an error for an invalid option" do
      assert {:error,
              %Image.Error{message: "Invalid option or option value for draw_circle: bogus: 1"}} =
               Draw.circle(white_image(), 10, 10, 5, bogus: 1)
    end

    test "circle!/5 returns the image or raises" do
      drawn = Draw.circle!(white_image(), 10, 10, 5, color: :green)
      assert Image.get_pixel!(drawn, 10, 10) == [0, 128, 0]

      assert_raise Image.Error, fn ->
        Draw.circle!(white_image(), 10, 10, 5, color: :not_a_color)
      end
    end
  end

  describe "line/6" do
    test "draws a line" do
      assert {:ok, %Vimage{} = drawn} = Draw.line(white_image(), 0, 0, 19, 19, color: :red)
      assert Image.get_pixel!(drawn, 10, 10) == [255, 0, 0]
      assert Image.get_pixel!(drawn, 0, 10) == [255, 255, 255]
    end

    test "returns an error for an invalid option" do
      assert {:error,
              %Image.Error{message: "Invalid option or option value for draw_line: bogus: 1"}} =
               Draw.line(white_image(), 0, 0, 19, 19, bogus: 1)
    end

    test "line!/6 returns the image or raises" do
      drawn = Draw.line!(white_image(), 0, 0, 19, 19, color: :red)
      assert Image.get_pixel!(drawn, 0, 0) == [255, 0, 0]

      assert_raise Image.Error, fn ->
        Draw.line!(white_image(), 0, 0, 19, 19, color: :not_a_color)
      end
    end
  end

  describe "flood/4" do
    test "flood fills an image from a starting point" do
      assert {:ok, {%Vimage{} = flooded, box}} =
               Draw.flood(white_image(), 0, 0, color: :red, equal: true)

      assert box == %{left: 0, top: 0, width: 20, height: 20}
      assert Image.get_pixel!(flooded, 10, 10) == [255, 0, 0]
    end

    test "returns an error for an invalid option" do
      assert {:error,
              %Image.Error{message: "Invalid option or option value for draw_flood: bogus: 1"}} =
               Draw.flood(white_image(), 0, 0, bogus: 1)
    end

    test "flood!/4 returns the image or raises" do
      flooded = Draw.flood!(white_image(), 0, 0, color: :red, equal: true)
      assert Image.get_pixel!(flooded, 10, 10) == [255, 0, 0]

      assert_raise Image.Error, fn ->
        Draw.flood!(white_image(), 0, 0, color: :not_a_color)
      end
    end
  end

  describe "mask/5" do
    test "draws a mask on an image" do
      assert {:ok, %Vimage{} = drawn} = Draw.mask(white_image(), bw_mask(), 2, 2, color: :blue)
      assert Image.get_pixel!(drawn, 5, 5) == [0, 0, 255]
      assert Image.get_pixel!(drawn, 15, 15) == [255, 255, 255]
    end

    test "returns an error for an invalid option" do
      assert {:error,
              %Image.Error{message: "Invalid option or option value for draw_mask: bogus: 1"}} =
               Draw.mask(white_image(), bw_mask(), 2, 2, bogus: 1)
    end
  end

  describe "image/5" do
    test "draws a sub-image over an image" do
      sub_image = Image.new!(5, 5, color: :green)

      assert {:ok, %Vimage{} = drawn} = Draw.image(white_image(), sub_image, 3, 3)
      assert Image.get_pixel!(drawn, 5, 5) == [0, 128, 0]
      assert Image.get_pixel!(drawn, 15, 15) == [255, 255, 255]
    end

    test "the third argument is the left offset and the fourth the top offset" do
      sub_image = Image.new!(2, 2, color: :green)

      assert {:ok, drawn} = Draw.image(white_image(), sub_image, 12, 2)
      assert Image.get_pixel!(drawn, 12, 2) == [0, 128, 0]
      assert Image.get_pixel!(drawn, 2, 12) == [255, 255, 255]
    end

    test "the :mode option selects how the sub-image combines" do
      base = Image.new!(20, 20, color: [10, 20, 30])
      sub_image = Image.new!(5, 5, color: [10, 10, 10])

      assert {:ok, set} = Draw.image(base, sub_image, 2, 2, mode: :set)
      assert {:ok, add} = Draw.image(base, sub_image, 2, 2, mode: :add)

      assert Image.get_pixel!(set, 3, 3) == [10, 10, 10]
      assert Image.get_pixel!(add, 3, 3) == [20, 30, 40]
    end

    test "returns an error for an invalid combine mode" do
      sub_image = Image.new!(5, 5, color: :green)

      assert {:error, %Image.Error{reason: :unknown_combine_mode, message: message}} =
               Draw.image(white_image(), sub_image, 3, 3, mode: :not_a_mode)

      assert message =~ "Invalid combine mode"
    end

    test "returns an error for an invalid combine mode on a mutable image" do
      sub_image = Image.new!(5, 5, color: :green)

      assert {:ok, %Vimage{}} =
               Image.mutate(white_image(), fn mutable ->
                 assert {:error, %Image.Error{reason: :unknown_combine_mode, message: message}} =
                          Draw.image(mutable, sub_image, 3, 3, mode: :not_a_mode)

                 assert message =~ "Invalid combine mode"
                 :ok
               end)
    end

    test "image!/5 returns the image" do
      sub_image = Image.new!(5, 5, color: :green)

      drawn = Draw.image!(white_image(), sub_image, 3, 3)
      assert Image.get_pixel!(drawn, 5, 5) == [0, 128, 0]
    end
  end

  describe "smudge/6" do
    test "smudges a section of an image" do
      assert {:ok, %Vimage{} = smudged} = Draw.smudge(white_image(), 2, 2, 5, 5)
      assert Image.shape(smudged) == {20, 20, 3}
    end

    test "returns an error for an invalid option" do
      assert {:error,
              %Image.Error{message: "Invalid option or option value for draw_smudge: bogus: 1"}} =
               Draw.smudge(white_image(), 2, 2, 5, 5, bogus: 1)
    end
  end

  describe "drawing on a MutableImage within Image.mutate/2" do
    test "point, rect, circle and line mutate the image in place" do
      assert {:ok, %Vimage{} = mutated} =
               Image.mutate(white_image(), fn mutable ->
                 {:ok, _} = Draw.point(mutable, 1, 1, color: :red)
                 {:ok, _} = Draw.rect(mutable, 3, 3, 4, 4, color: :blue)
                 {:ok, _} = Draw.circle(mutable, 14, 14, 3, color: :green)
                 {:ok, _} = Draw.line(mutable, 0, 19, 19, 19, color: :black)
                 :ok
               end)

      assert Image.get_pixel!(mutated, 1, 1) == [255, 0, 0]
      assert Image.get_pixel!(mutated, 4, 4) == [0, 0, 255]
      assert Image.get_pixel!(mutated, 14, 14) == [0, 128, 0]
      assert Image.get_pixel!(mutated, 10, 19) == [0, 0, 0]
    end

    test "rect with a wide stroke mutates the image in place" do
      assert {:ok, %Vimage{} = mutated} =
               Image.mutate(white_image(), fn mutable ->
                 {:ok, _} =
                   Draw.rect(mutable, 2, 2, 10, 10, color: :red, fill: false, stroke_width: 2)

                 :ok
               end)

      assert Image.get_pixel!(mutated, 3, 3) == [255, 0, 0]
    end

    test "drawing on a mutable image returns the mutable image" do
      sub_image = Image.new!(2, 2, color: :green)

      assert {:ok, %Vimage{}} =
               Image.mutate(white_image(), fn mutable ->
                 assert {:ok, %MutableImage{}} = Draw.point(mutable, 1, 1)
                 assert {:ok, %MutableImage{}} = Draw.rect(mutable, 3, 3, 4, 4)
                 assert {:ok, %MutableImage{}} = Draw.circle(mutable, 14, 14, 3)
                 assert {:ok, %MutableImage{}} = Draw.image(mutable, sub_image, 1, 1)
                 assert {:ok, %MutableImage{}} = Draw.smudge(mutable, 2, 2, 5, 5)
                 assert {:ok, {%MutableImage{}, _box}} = Draw.flood(mutable, 0, 0)
                 assert %MutableImage{} = Draw.flood!(mutable, 0, 0)
                 :ok
               end)
    end

    test "flood on a mutable image returns the bounding box" do
      assert {:ok, {%Vimage{} = flooded, box}} =
               Image.mutate(Image.new!(6, 6, color: :white), fn mutable ->
                 Draw.flood(mutable, 0, 0, color: :red, equal: true)
               end)

      assert box == %{left: 0, top: 0, width: 6, height: 6}
      assert Image.get_pixel!(flooded, 3, 3) == [255, 0, 0]
    end

    test "mask on a mutable image" do
      assert {:ok, %Vimage{} = mutated} =
               Image.mutate(white_image(), fn mutable ->
                 {:ok, _} = Draw.mask(mutable, bw_mask(), 5, 5, color: :blue)
                 :ok
               end)

      assert Image.get_pixel!(mutated, 8, 8) == [0, 0, 255]
    end

    test "smudge on a mutable image" do
      assert {:ok, %Vimage{} = mutated} =
               Image.mutate(white_image(), fn mutable ->
                 {:ok, _} = Draw.smudge(mutable, 2, 2, 5, 5)
                 :ok
               end)

      assert Image.shape(mutated) == {20, 20, 3}
    end

    test "image on a mutable image" do
      sub_image = Image.new!(5, 5, color: :green)

      assert {:ok, %Vimage{} = mutated} =
               Image.mutate(white_image(), fn mutable ->
                 {:ok, _} = Draw.image(mutable, sub_image, 3, 3)
                 :ok
               end)

      assert Image.get_pixel!(mutated, 5, 5) == [0, 128, 0]
    end

    test "invalid options on a mutable image return an error" do
      assert {:ok, %Vimage{}} =
               Image.mutate(white_image(), fn mutable ->
                 assert {:error,
                         %Image.Error{
                           message: "Invalid option or option value for draw_point: bogus: true"
                         }} =
                          Draw.point(mutable, 1, 1, bogus: true)

                 :ok
               end)
    end
  end

  describe "Image.Options.Draw" do
    test "flood :equal option is normalised to a boolean" do
      assert {:ok, %{equal: true}} =
               Image.Options.Draw.validate_options(white_image(), :flood, equal: 1)

      assert {:ok, %{equal: false}} =
               Image.Options.Draw.validate_options(white_image(), :flood, equal: nil)
    end

    test "fill option is normalised to a boolean" do
      assert {:ok, %{fill: true}} =
               Image.Options.Draw.validate_options(white_image(), :rect, fill: 1)

      assert {:ok, %{fill: false}} =
               Image.Options.Draw.validate_options(white_image(), :circle, fill: false)
    end
  end

  describe "drawing an image whose pixels cannot be read" do
    # A JPEG with a readable header but only half its data: it opens, and
    # fails when its pixels are read.
    setup do
      whole = File.read!(Path.join(__DIR__, "support/images/Hong-Kong-2015-07-1998.jpg"))
      broken = Image.from_binary!(binary_part(whole, 0, div(byte_size(whole), 2)))
      {:ok, mutable} = Vix.Vips.MutableImage.new(white_image())
      {:ok, broken: broken, mutable: mutable}
    end

    test "image/5 returns an error on an image", %{broken: broken} do
      assert {:error, %Image.Error{operation: :draw_image}} =
               Draw.image(white_image(), broken, 0, 0)
    end

    test "image/5 returns an error on a mutable image", %{broken: broken, mutable: mutable} do
      assert {:error, %Image.Error{operation: :draw_image}} = Draw.image(mutable, broken, 0, 0)
    end

    test "mask/5 returns an error on an image", %{broken: broken} do
      assert {:error, %Image.Error{operation: :draw_mask}} =
               Draw.mask(white_image(), broken, 0, 0)
    end

    test "mask/5 returns an error on a mutable image", %{broken: broken, mutable: mutable} do
      assert {:error, %Image.Error{operation: :draw_mask}} = Draw.mask(mutable, broken, 0, 0)
    end
  end

  describe "every drawing function with default options" do
    test "point, rect, circle, line, flood, mask with default options" do
      mask = Image.new!(5, 5, color: 255) |> Image.to_colorspace!(:bw)

      assert {:ok, _} = Draw.point(rgb_image(), 1, 1)
      assert {:ok, _} = Draw.rect(rgb_image(), 1, 1, 3, 3)
      assert {:ok, _} = Draw.circle(rgb_image(), 10, 10, 4)
      assert {:ok, _} = Draw.line(rgb_image(), 0, 0, 9, 9)
      assert {:ok, _} = Draw.flood(rgb_image(), 0, 0)
      assert {:ok, _} = Draw.mask(rgb_image(), mask, 1, 1)
    end

    test "bang variants with default options" do
      assert %Vix.Vips.Image{} = Draw.rect!(rgb_image(), 1, 1, 3, 3)
      assert %Vix.Vips.Image{} = Draw.circle!(rgb_image(), 10, 10, 4)
      assert %Vix.Vips.Image{} = Draw.line!(rgb_image(), 0, 0, 9, 9)
      assert %Vix.Vips.Image{} = Draw.flood!(rgb_image(), 0, 0)
    end
  end

  describe "invalid positions and sizes" do
    test "an invalid position or size returns :invalid_argument" do
      image = Image.new!(20, 20, color: :red)
      mask = Image.to_colorspace!(Image.new!(2, 2, color: 255), :bw)

      assert {:error, %Image.Error{operation: :point}} = Image.Draw.point(image, -1, 1)
      assert {:error, %Image.Error{operation: :rect}} = Image.Draw.rect(image, 1, 1, -5, 2)
      assert {:error, %Image.Error{operation: :circle}} = Image.Draw.circle(image, :a, 1, 1)
      assert {:error, %Image.Error{operation: :line}} = Image.Draw.line(image, 1, 1, 1.5, 2)
      assert {:error, %Image.Error{operation: :image}} = Image.Draw.image(image, image, -1, 0)
      assert {:error, %Image.Error{operation: :flood}} = Image.Draw.flood(image, -1, 0)
      assert {:error, %Image.Error{operation: :mask}} = Image.Draw.mask(image, mask, -1, 0)
      assert {:error, %Image.Error{operation: :smudge}} = Image.Draw.smudge(image, 0, 0, 0, 5)
    end

    test "a position outside the range libvips accepts" do
      image = Image.new!(20, 20, color: :red)

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :draw_rect}} =
               Image.Draw.point(image, 2_000_000_000_000, 1)
    end
  end
end
