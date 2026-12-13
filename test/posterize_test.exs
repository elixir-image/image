defmodule Image.PosterizeTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  describe "posterize/2 and posterize!/2" do
    setup do
      %{
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "with 2 levels produces only 2 distinct values per band", %{hk: image} do
      {:ok, p2} = Image.posterize(image, 2)

      values =
        for x <- 0..(Image.width(image) - 1)//200,
            y <- 0..(Image.height(image) - 1)//200,
            do: Image.get_pixel!(p2, x, y)

      r_values = values |> Enum.map(&hd/1) |> Enum.uniq()
      assert length(r_values) <= 2
    end

    test "spreads the levels from the lowest value to the highest" do
      image = Image.new!(1, 1, color: [0, 127, 128])
      assert Image.get_pixel!(Image.posterize!(image, 2), 0, 0) == [0, 0, 255]

      image = Image.new!(1, 1, color: [100, 150, 200])
      assert Image.get_pixel!(Image.posterize!(image, 4), 0, 0) == [85, 170, 255]
      assert Image.get_pixel!(Image.posterize!(image, 3), 0, 0) == [128, 128, 255]
    end

    test "spreads the levels over a 16-bit or float band's range", %{hk: image} do
      {:ok, rgb16} = Image.to_colorspace(image, :rgb16)
      {:ok, posterized} = Image.posterize(rgb16, 2)
      assert Vix.Vips.Image.format(posterized) == :VIPS_FORMAT_USHORT
      assert band_values(posterized) == [0, 65_535]

      {:ok, scrgb} = Image.to_colorspace(image, :scrgb)
      {:ok, posterized} = Image.posterize(scrgb, 3)
      assert band_values(posterized) -- [0.0, 0.5, 1.0] == []
    end

    test "keeps the alpha band and every page" do
      translucent = Image.new!(2, 2, color: [200, 50, 100, 128])
      assert Image.get_pixel!(Image.posterize!(translucent, 2), 0, 0) == [255, 0, 0, 128]

      gif = Image.open!(image_path("animated.gif"), pages: :all)
      assert Image.pages(Image.posterize!(gif, 4)) == Image.pages(gif)
    end

    test "returns an error for a colour space whose bands have other ranges", %{hk: image} do
      for colorspace <- [:lab, :lch, :oklab] do
        {:ok, converted} = Image.to_colorspace(image, colorspace)

        assert {:error, %Image.Error{reason: :invalid_argument, value: ^colorspace}} =
                 Image.posterize(converted, 4)
      end
    end

    test "with 256 levels is effectively a no-op", %{hk: image} do
      orig = Image.get_pixel!(image, 100, 100)
      {:ok, p} = Image.posterize(image, 256)
      assert Image.get_pixel!(p, 100, 100) == orig
    end

    test "returns an error for out-of-range levels", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 1}} =
               Image.posterize(image, 1)

      assert {:error, %Image.Error{reason: :invalid_argument, value: 257}} =
               Image.posterize(image, 257)
    end

    test "returns an error for levels of the wrong type", %{hk: image} do
      for levels <- [nil, "", :"", :bad, [1], %{}] ++ [2.5] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^levels}} =
                 Image.posterize(image, levels),
               "#{inspect(levels)} was not rejected"
      end
    end

    test "posterize!/2 raises Image.Error, not FunctionClauseError", %{hk: image} do
      assert_raise Image.Error, fn -> Image.posterize!(image, 1) end
    end
  end

  # The distinct values in the image's first band, from a sample of its pixels.
  defp band_values(image) do
    for x <- 0..(Image.width(image) - 1)//50,
        y <- 0..(Image.height(image) - 1)//50,
        uniq: true do
      image
      |> Image.get_pixel!(x, y)
      |> hd()
    end
    |> Enum.sort()
  end
end
