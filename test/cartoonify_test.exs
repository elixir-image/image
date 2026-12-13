defmodule Image.CartoonifyTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  setup_all do
    {:ok, photo: Image.thumbnail!(Image.open!(image_path("Hong-Kong-2015-07-1998.jpg")), 400)}
  end

  describe "cartoonify/2" do
    test "gives an 8-bit sRGB image, or a grey one for :bw, keeping alpha" do
      cat = Image.open!(image_path("cat.png"))

      assert {:ok, cartoon} = Image.cartoonify(cat)
      assert Image.shape(cartoon) == Image.shape(cat)
      assert Vimage.format(cartoon) == :VIPS_FORMAT_UCHAR
      assert Image.colorspace(cartoon) == :srgb

      assert {:ok, grey} = Image.cartoonify(cat, color_reduction: :bw)
      assert Image.bands(grey) == 2
      assert Image.colorspace(grey) == :bw
    end

    test "fills the dark areas with black and keeps the light ones" do
      image =
        Image.join!([Image.new!(20, 20, color: [40, 40, 40]), Image.new!(20, 20, color: :white)],
          across: 2
        )

      cartoon = Image.cartoonify!(image, line_strength: 0, color_reduction: 0)
      assert Image.get_pixel!(cartoon, 5, 10) == [0, 0, 0]
      assert Image.get_pixel!(cartoon, 35, 10) == [255, 255, 255]
    end

    test "draws more black as the line strength rises", %{photo: photo} do
      shares =
        for line_strength <- [0, 50, 100] do
          black_share(Image.cartoonify!(photo, line_strength: line_strength))
        end

      assert shares == Enum.sort(shares)
      assert List.last(shares) > List.first(shares) + 0.05
    end

    test "uses fewer colors as the color reduction rises", %{photo: photo} do
      counts =
        for color_reduction <- [0, 50, 100] do
          color_count(Image.cartoonify!(photo, line_strength: 0, color_reduction: color_reduction))
        end

      assert counts == Enum.sort(counts, :desc)
      assert List.last(counts) < List.first(counts) / 2
    end

    test "gives a lighter grey image in a few flat levels for :bw", %{photo: photo} do
      grey = Image.cartoonify!(photo, line_strength: 0, color_reduction: :bw)

      assert Image.bands(grey) == 1

      assert Vix.Vips.Operation.avg!(grey) >
               Vix.Vips.Operation.avg!(Image.to_colorspace!(photo, :bw))

      assert grey_level_count(grey) < grey_level_count(Image.to_colorspace!(photo, :bw)) / 4
    end

    test "keeps every page, and draws an image smaller than its filters" do
      gif = Image.open!(image_path("animated.gif"), pages: :all)
      assert Image.pages(Image.cartoonify!(gif)) == Image.pages(gif)

      for {width, height} <- [{1, 1}, {2, 7}, {4, 9}] do
        assert {:ok, _cartoon} = Image.cartoonify(Image.new!(width, height, color: :white))
      end
    end

    test "returns an error for an invalid option", %{photo: photo} do
      for options <- [
            [line_strength: -1],
            [line_strength: 101],
            [line_strength: "50"],
            [line_strength: :bw],
            [color_reduction: nil],
            [color_reduction: :color]
          ] do
        assert {:error, %Image.Error{reason: :invalid_option, operation: :cartoonify}} =
                 Image.cartoonify(photo, options)
      end

      assert_raise Image.Error, fn -> Image.cartoonify!(photo, line_strength: 200) end
    end
  end

  # The share of pixels that are black or nearly so.
  defp black_share(image) do
    {:ok, histogram} = Vix.Vips.Operation.hist_find(Image.to_colorspace!(image, :bw))
    {:ok, counts} = Vimage.to_list(histogram)
    counts = List.flatten(counts)

    Enum.sum(Enum.take(counts, 20)) / Enum.sum(counts)
  end

  defp grey_level_count(image) do
    {:ok, histogram} = Vix.Vips.Operation.hist_find(image)
    {:ok, counts} = Vimage.to_list(histogram)

    counts
    |> List.flatten()
    |> Enum.count(&(&1 > 0))
  end

  defp color_count(image) do
    {:ok, binary} = Vimage.write_to_binary(image)

    for <<red, green, blue <- binary>>, uniq: true do
      {red, green, blue}
    end
    |> length()
  end
end
