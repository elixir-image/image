defmodule Image.AnalysisCoverageTest do
  use ExUnit.Case, async: true

  import Image.TestSupport
  alias Vix.Vips.Image, as: Vimage

  describe "Image.delta_e/3" do
    test "identical colors have zero difference in all versions" do
      for version <- [:de00, :de76, :decmc] do
        assert {:ok, +0.0} = Image.delta_e([0, 0, 0], [0, 0, 0], version)
      end
    end

    test "black and white are completely different" do
      assert {:ok, 100.0} = Image.delta_e([0, 0, 0], [255, 255, 255])
      assert {:ok, 100.0} = Image.delta_e([0, 0, 0], [255, 255, 255], :de76)
    end

    test "different versions return different distances" do
      assert {:ok, de00} = Image.delta_e(:green, :misty_rose, :de00)
      assert {:ok, de76} = Image.delta_e(:green, :misty_rose, :de76)
      assert {:ok, decmc} = Image.delta_e(:green, :misty_rose, :decmc)

      assert de00 != de76
      assert de76 != decmc
    end

    test "colors can be expressed as names or hex strings" do
      assert {:ok, distance} = Image.delta_e(:misty_rose, "#ffe4e1")
      assert_in_delta distance, 0.0, 0.001
    end

    test "images can be used in place of colors" do
      red = Image.new!(1, 1, color: :red)
      blue = Image.new!(1, 1, color: :blue)

      assert {:ok, distance} = Image.delta_e(red, blue)
      assert distance > 0

      assert {:ok, ^distance} = Image.delta_e(red, :blue)
      assert {:ok, ^distance} = Image.delta_e(:red, blue)
    end

    test "returns an error for an invalid version" do
      assert {:error,
              %Image.Error{reason: :invalid_argument, operation: :delta_e, value: :de99} = error} =
               Image.delta_e([0, 0, 0], [255, 255, 255], :de99)

      assert Exception.message(error) =~ "Invalid delta_e version :de99"
    end

    test "delta_e!/3 returns the distance" do
      assert Image.delta_e!([0, 0, 0], [255, 255, 255]) == 100.0
    end

    test "delta_e!/3 raises for an invalid version" do
      assert_raise Image.Error, fn ->
        Image.delta_e!([0, 0, 0], [255, 255, 255], :de99)
      end
    end
  end

  describe "Image.dhash/2 and Image.hamming_distance/3" do
    setup do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, %{image: image}}
    end

    test "dhash/1 returns a 64-bit hash by default", %{image: image} do
      assert {:ok, hash} = Image.dhash(image)
      assert bit_size(hash) == 64
    end

    test "dhash/2 supports other hash sizes", %{image: image} do
      assert {:ok, hash} = Image.dhash(image, 16)
      assert bit_size(hash) == 16
    end

    test "dhash/1 is deterministic", %{image: image} do
      assert {:ok, hash_1} = Image.dhash(image)
      assert {:ok, hash_2} = Image.dhash(image)
      assert hash_1 == hash_2
    end

    test "hamming_distance/2 of an image with itself is zero", %{image: image} do
      assert {:ok, 0} = Image.hamming_distance(image, image)
    end

    test "hamming_distance/2 of different images is large", %{image: image} do
      other = Image.open!(image_path("Singapore-2016-09-5887.jpg"))

      assert {:ok, distance} = Image.hamming_distance(image, other)
      assert distance > 20
    end

    test "hamming_distance/3 accepts binary hashes" do
      assert {:ok, 0} = Image.hamming_distance(<<0::64>>, <<0::64>>, 64)

      assert {:ok, 16} =
               Image.hamming_distance(<<0::64>>, <<255, 255, 0, 0, 0, 0, 0, 0>>, 64)
    end

    test "dhash/2 returns a bitstring when the size is not a multiple of 8", %{image: image} do
      assert {:ok, hash} = Image.dhash(image, 36)
      assert bit_size(hash) == 36
      refute is_binary(hash)
    end

    test "hamming_distance/3 of images works for any hash size", %{image: image} do
      other = Image.open!(image_path("Singapore-2016-09-5887.jpg"))

      assert {:ok, 0} = Image.hamming_distance(image, image, 36)
      assert {:ok, distance} = Image.hamming_distance(image, other, 36)
      assert distance in 1..36
    end

    test "hamming_distance/3 accepts bitstring hashes" do
      assert {:ok, 2} = Image.hamming_distance(<<0b1011::4>>, <<0b0001::4>>)
    end

    test "hamming_distance/3 returns an error for hashes of different sizes" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :hamming_distance}} =
               Image.hamming_distance(<<0::64>>, <<0::36>>)
    end

    test "hamming_distance/3 returns an error for an image and a hash", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :hamming_distance}} =
               Image.hamming_distance(image, <<0::64>>)
    end

    test "hamming_distance/3 returns an error for an invalid hash size", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 0}} =
               Image.hamming_distance(image, image, 0)
    end
  end

  describe "Image.histogram/1" do
    test "returns a 256x1 histogram with the same bands as the image" do
      image = Image.new!(3, 3, color: [0, 128, 0])

      assert {:ok, histogram} = Image.histogram(image)
      assert Image.shape(histogram) == {256, 1, 3}
    end

    test "counts pixels per band value" do
      image = Image.new!(3, 3, color: [0, 128, 0])
      {:ok, histogram} = Image.histogram(image)

      # All nine pixels are 0 in the red and blue bands and 128
      # in the green band.
      assert Image.get_pixel!(histogram, 0, 0) == [9, 0, 9]
      assert Image.get_pixel!(histogram, 128, 0) == [0, 9, 0]
    end
  end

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

  describe "Image.preview/1 and Image.p/1" do
    setup do
      original = System.get_env("LC_TERMINAL")
      System.put_env("LC_TERMINAL", "not-an-iterm")

      on_exit(fn ->
        if original do
          System.put_env("LC_TERMINAL", original)
        else
          System.delete_env("LC_TERMINAL")
        end
      end)

      {:ok, %{image: Image.new!(2, 2, color: :red)}}
    end

    test "preview/1 returns an error on an unsupported terminal", %{image: image} do
      assert {:error, %Image.Error{reason: :unsupported_terminal, message: message}} =
               Image.preview(image)

      assert message =~ "Unsupported terminal"
    end

    test "preview/1 of an :ok tuple returns the error unwrapped", %{image: image} do
      assert {:error, %Image.Error{reason: :unsupported_terminal}} = Image.preview({:ok, image})
    end

    test "preview/1 returns the image as given, not the resized preview" do
      original_width = System.get_env("IMAGE_PREVIEW_MAX_WIDTH")
      System.put_env("LC_TERMINAL", "iTerm2")
      System.put_env("IMAGE_PREVIEW_MAX_WIDTH", "4")

      on_exit(fn ->
        if original_width do
          System.put_env("IMAGE_PREVIEW_MAX_WIDTH", original_width)
        else
          System.delete_env("IMAGE_PREVIEW_MAX_WIDTH")
        end
      end)

      image = Image.new!(8, 8, color: :red)

      output =
        ExUnit.CaptureIO.capture_io(fn ->
          assert %Vimage{} = previewed = Image.preview(image)
          assert Image.shape(previewed) == {8, 8, 3}

          assert {:ok, %Vimage{} = previewed} = Image.preview({:ok, image})
          assert Image.shape(previewed) == {8, 8, 3}
        end)

      assert output =~ "1337;File="
    end

    test "p/1 delegates to preview/1", %{image: image} do
      assert {:error, %Image.Error{reason: :unsupported_terminal, message: message}} =
               Image.p(image)

      assert message =~ "Unsupported terminal"
    end
  end

  describe "an image whose pixels cannot be read" do
    # A JPEG with a readable header but only half its data: it opens, and
    # fails when its pixels are read.
    setup do
      whole = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))
      broken = Image.from_binary!(binary_part(whole, 0, div(byte_size(whole), 2)))
      {:ok, broken: broken, broken_alpha: Image.add_alpha!(broken, :opaque)}
    end

    test "dominant_color/2 returns an error", %{broken: broken, broken_alpha: broken_alpha} do
      assert {:error, %Image.Error{}} = Image.dominant_color(broken)
      assert {:error, %Image.Error{}} = Image.dominant_color(broken_alpha)
      assert {:error, %Image.Error{}} = Image.dominant_color(broken_alpha, method: :imagequant)
    end

    test "delta_e/3 returns an error", %{broken: broken} do
      assert {:error, %Image.Error{}} = Image.delta_e(broken, :red)
      assert {:error, %Image.Error{}} = Image.delta_e(:red, broken)
    end

    test "dhash/2 returns an error", %{broken: broken} do
      assert {:error, %Image.Error{}} = Image.dhash(broken)
    end

    test "equalize/2 with :luminance returns an error", %{broken: broken} do
      assert {:error, %Image.Error{}} = Image.equalize(broken, :luminance)
    end
  end
end
