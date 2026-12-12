defmodule Image.ReplaceColor.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  # A green base with a red square composed at (15, 15) gives a
  # scene with a known chroma (green) background and a known
  # foreground color for chroma and replacement tests.
  defp scene do
    base = Image.new!(40, 40, color: :green)
    foreground = Image.new!(10, 10, color: :red)

    base
    |> Image.compose!(foreground, x: 15, y: 15)
    |> Image.flatten!()
  end

  test "Replace color retains the DPI (resolution) of the final image" do
    image = Image.open!("./test/support/images/Hong-Kong-2015-07-1998.jpg")
    xres = Vix.Vips.Image.xres(image)
    yres = Vix.Vips.Image.yres(image)

    {:ok, replaced} = Image.replace_color(image, replace_with: 255)
    assert Vix.Vips.Image.xres(replaced) == xres
    assert Vix.Vips.Image.yres(replaced) == yres
  end

  describe "Image.replace_color/2" do
    test "replaces a color selected by threshold" do
      image = Image.new!(10, 10, color: :red)

      assert {:ok, replaced} = Image.replace_color(image, color: :red, replace_with: :blue)
      assert Image.get_pixel!(replaced, 5, 5) == [0, 0, 255]
    end

    test "replaces a color with blending" do
      assert {:ok, replaced} =
               Image.replace_color(scene(),
                 color: :green,
                 replace_with: :white,
                 blend: true
               )

      assert Image.get_pixel!(replaced, 0, 0) == [255, 255, 255]
    end

    test "returns an error for an invalid option" do
      assert {:error, %Image.Error{}} =
               Image.replace_color(scene(), color: :bogus_color)
    end

    test "replace_color!/2 returns an image" do
      image = Image.new!(10, 10, color: :red)
      assert %Vimage{} = Image.replace_color!(image, color: :red, replace_with: :blue)
    end

    test "replace_color!/2 raises for an invalid option" do
      assert_raise Image.Error, fn ->
        Image.replace_color!(scene(), color: :bogus_color)
      end
    end

    test "replace_color/1" do
      image = Image.open!(image_path("chroma_key/greenscreen.jpg"))
      assert {:ok, %Vimage{}} = Image.replace_color(image)
    end

    test "replace_color!/1" do
      image = Image.open!(image_path("chroma_key/greenscreen.jpg"))
      assert %Vimage{} = Image.replace_color!(image)
    end
  end
end
