defmodule Image.KMeansTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  describe "Image.k_means/2 and Image.reduce_colors/2" do
    setup do
      image =
        image_path("Kip_small.jpg")
        |> Image.open!()
        |> Image.thumbnail!(32)

      {:ok, %{image: image}}
    end

    test "k_means/2 returns the requested number of clusters", %{image: image} do
      assert {:ok, colors} = Image.k_means(image, num_clusters: 4)
      assert length(colors) == 4

      for color <- colors do
        assert [_r, _g, _b] = color
        assert Enum.all?(color, &is_integer/1)
      end
    end

    test "k_means/2 is deterministic and accepts a seed", %{image: image} do
      assert Image.k_means(image, num_clusters: 4) == Image.k_means(image, num_clusters: 4)
      assert {:ok, [_, _, _, _]} = Image.k_means(image, num_clusters: 4, seed: 7)
    end

    test "k_means/2 returns the heaviest cluster first" do
      blue = Image.new!(1, 1, color: :blue)
      red = Image.new!(1, 1, color: :red)
      image = Image.join!([blue, red, red, red], across: 4)

      assert {:ok, [[255, 0, 0], [0, 0, 255]]} = Image.k_means(image, num_clusters: 2)
    end

    test "k_means/2 returns fewer clusters for an image with fewer colors" do
      image =
        Image.join!([Image.new!(2, 2, color: :red), Image.new!(2, 2, color: :blue)], across: 2)

      assert {:ok, [_, _]} = Image.k_means(image, num_clusters: 10)
    end

    test "k_means!/2 returns a list of colors", %{image: image} do
      assert colors = Image.k_means!(image, num_clusters: 3)
      assert length(colors) == 3
    end

    test "reduce_colors/2 returns an image of the same shape", %{image: image} do
      assert {:ok, reduced} = Image.reduce_colors(image, colors: 4)
      assert Image.shape(reduced) == Image.shape(image)
      assert length(color_counts(reduced)) <= 4
    end

    test "reduce_colors/2 recolors pixels with the k_means/2 colors", %{image: image} do
      {:ok, colors} = Image.k_means(image, num_clusters: 4)
      {:ok, reduced} = Image.reduce_colors(image, colors: 4)
      assert Enum.all?(color_counts(reduced), fn {color, _count} -> color in colors end)
    end

    test "reduce_colors!/2 returns an image", %{image: image} do
      assert %Vimage{} = Image.reduce_colors!(image, colors: 2)
    end

    test "k_means/2 returns an error for an invalid option value", %{image: image} do
      assert {:error,
              %Image.Error{
                reason: :invalid_option,
                operation: :k_means,
                value: {:num_clusters, 0}
              }} = Image.k_means(image, num_clusters: 0)
    end

    test "k_means/2 returns an error for an invalid seed", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option, operation: :k_means}} =
               Image.k_means(image, seed: 1.5)
    end

    test "reduce_colors/2 returns an error for an unknown option", %{image: image} do
      assert {:error,
              %Image.Error{
                reason: :invalid_option,
                operation: :reduce_colors,
                value: {:unknown_option, true}
              }} = Image.reduce_colors(image, unknown_option: true)
    end

    test "reduce_colors/2 returns an error for an invalid :colors", %{image: image} do
      assert {:error,
              %Image.Error{
                reason: :invalid_option,
                operation: :reduce_colors,
                value: {:colors, "4"}
              }} = Image.reduce_colors(image, colors: "4")
    end

    test "reduce_colors/2 returns an error for an image with no opaque pixels" do
      assert {:error, %Image.Error{reason: :no_opaque_pixels, operation: :reduce_colors}} =
               Image.reduce_colors(Image.new!(2, 2, color: [0, 0, 0, 0]))
    end

    test "reduce_colors/2 preserves the band format of the image" do
      image = Image.new!(2, 2, color: [255, 0, 0])

      assert {:ok, reduced} = Image.reduce_colors(image, colors: 1)
      assert Image.band_format(reduced) == Image.band_format(image)
      assert [{[255, 0, 0], 4}] = color_counts(reduced)
    end

    test "reduce_colors/2 replaces near colors with one between them" do
      image =
        Image.join!(
          [Image.new!(1, 1, color: [100, 100, 100]), Image.new!(1, 1, color: [101, 101, 101])],
          across: 2
        )

      assert {:ok, reduced} = Image.reduce_colors(image, colors: 1)
      assert [{[r, g, b], 2}] = color_counts(reduced)
      assert Enum.all?([r, g, b], &(&1 in 100..101))
    end

    test "reduce_colors/2 keeps the alpha band" do
      opaque = Image.new!(2, 2, color: [255, 0, 0, 255])
      clear = Image.new!(2, 2, color: [0, 255, 0, 0])
      image = Image.join!([opaque, clear], across: 2)

      assert {:ok, reduced} = Image.reduce_colors(image, colors: 2)
      assert Image.get_pixel!(reduced, 0, 0) == [255, 0, 0, 255]
      assert [_r, _g, _b, 0] = Image.get_pixel!(reduced, 3, 0)
    end

    test "reduce_colors/2 returns the image in its original colorspace", %{image: image} do
      for colorspace <- [:srgb, :cmyk, :bw, :grey16, :rgb16, :hsv] do
        source = Image.to_colorspace!(image, colorspace)

        assert {:ok, reduced} = Image.reduce_colors(source, colors: 4)

        assert Image.colorspace(reduced) == colorspace
        assert Image.bands(reduced) == Image.bands(source)
        assert Image.band_format(reduced) == Image.band_format(source)
      end
    end

    test "reduce_colors/2 reduces a single-pixel image" do
      assert {:ok, reduced} = Image.reduce_colors(Image.new!(1, 1, color: :red), colors: 2)
      assert [{[255, 0, 0], 1}] = color_counts(reduced)
    end

    test "reduce_colors/2 uses more than 256 colors when asked" do
      image =
        image_path("Hong-Kong-2015-07-1998.jpg")
        |> Image.open!()
        |> Image.thumbnail!(40)

      assert length(color_counts(image)) > 300

      assert {:ok, reduced} = Image.reduce_colors(image, colors: 300, max_iterations: 5)
      assert length(color_counts(reduced)) > 256
    end

    test "k_means with default options" do
      assert {:ok, _colors} = Image.k_means(Image.new!(4, 4, color: [10, 20, 30]))
    end
  end
end
