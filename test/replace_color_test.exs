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

  describe "Image.replace_color/2 on an image that is not 8-bit sRGB" do
    setup do
      image =
        100
        |> Image.new!(40, color: [40, 160, 90])
        |> Image.Draw.rect!(50, 0, 50, 40, color: [200, 80, 60])

      {:ok, image: image}
    end

    test "replaces what it replaces in the 8-bit image", %{image: image} do
      for colorspace <- [:rgb16, :scrgb, :lab],
          options <- [[], [color: "#28a05a"], [color: "#28a05a", threshold: 5]] do
        converted = Image.to_colorspace!(image, colorspace)
        replaced = Image.replace_color!(converted, [replace_with: "#804020"] ++ options)

        assert Image.colorspace(replaced) == colorspace
        assert Image.band_format(replaced) == Image.band_format(converted)
        assert srgb_pixel(replaced, 10) == [128, 64, 32]
        assert srgb_pixel(replaced, 90) == [200, 80, 60]
      end
    end

    test "keeps the alpha band", %{image: image} do
      for colorspace <- [:srgb, :rgb16, :scrgb, :lab] do
        replaced =
          image
          |> Image.add_alpha!(:opaque)
          |> Image.to_colorspace!(colorspace)
          |> Image.replace_color!(replace_with: "#804020")

        assert Image.colorspace(replaced) == colorspace
        assert srgb_pixel(replaced, 10) == [128, 64, 32, 255]
        assert srgb_pixel(replaced, 90) == [200, 80, 60, 255]
      end
    end

    test "keeps a greyscale image greyscale" do
      image = Image.Draw.rect!(Image.new!(100, 40, color: :black), 50, 0, 50, 40, color: :silver)

      for {colorspace, format} <- [bw: {:u, 8}, grey16: {:u, 16}] do
        grey = Image.to_colorspace!(image, colorspace)
        replaced = Image.replace_color!(grey, replace_with: :white)

        assert Image.colorspace(replaced) == colorspace
        assert Image.band_format(replaced) == format
        assert Image.Pixel.to_pixel(grey, :white) == Image.get_pixel(replaced, 10, 20)
        assert Image.get_pixel(replaced, 90, 20) == Image.get_pixel(grey, 90, 20)
      end
    end
  end

  defp srgb_pixel(image, x) do
    image
    |> Image.to_colorspace!(:srgb)
    |> Image.get_pixel!(x, 20)
  end
end
