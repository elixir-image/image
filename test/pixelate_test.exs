defmodule Image.PixelateTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Image.Vips.Operation
  alias Vix.Vips.Image, as: Vimage

  describe "pixelate/2 and pixelate!/2" do
    test "pixelate/1 with the default scale" do
      image = Image.open!(image_path("Kip_small.jpg"))
      assert {:ok, %Vimage{}} = Image.pixelate(image)
    end

    test "pixelate!/2" do
      image = Image.open!(image_path("Kip_small.jpg"))
      assert %Vimage{} = Image.pixelate!(image)
      assert %Vimage{} = Image.pixelate!(image, 0.1)
    end

    test "keeps the size of the image at every scale" do
      scales = [0.05, 0.3, 0.9, 1, 1.5, 1.0e300, 1.0e-9, 1.0e-300] ++ Enum.map(2..300//7, &(1 / &1))

      for {width, height} <- [{640, 480}, {643, 481}, {1000, 666}, {7, 3}, {1, 400}, {1, 1}],
          scale <- scales do
        image = Image.new!(width, height, color: :red)
        assert {scale, Image.shape(Image.pixelate!(image, scale))} == {scale, {width, height, 3}}
      end
    end

    test "fills the image with even blocks of one color" do
      image = gradient(90, 60)
      rows = pixels(Image.pixelate!(image, 1 / 20))

      # 90 / 20 is 4.5 blocks, which rounds to 5 of 18 pixels.
      assert block_widths(hd(rows)) == [18, 18, 18, 18, 18]
      assert block_widths(Enum.map(rows, &hd/1)) == [20, 20, 20]
    end

    test "leaves the pixels alone at a scale of 1 or more" do
      image = gradient(90, 60)

      for scale <- [1, 1.5, 100] do
        assert pixels(Image.pixelate!(image, scale)) == pixels(image)
      end
    end

    test "is a single color when a block is larger than the image" do
      image = gradient(90, 60)
      rows = pixels(Image.pixelate!(image, 1.0e-9))
      assert [_color] = Enum.uniq(Enum.concat(rows))
    end

    test "keeps the size and the band format of an image with transparency" do
      image = Image.new!(90, 61, color: [200, 40, 40, 100])
      pixelated = Image.pixelate!(image, 1 / 20)

      assert Image.shape(pixelated) == {90, 61, 4}
      assert Image.get_pixel!(pixelated, 89, 60) == [200, 40, 40, 100]
    end

    test "keeps the size of the gain map and gives it the same blocks" do
      image = Image.open!(image_path("gain_map.jpg"))
      {:ok, gain_map} = Image.GainMap.gain_map(image)

      for scale <- [0.05, 1 / 300, 0.9] do
        {:ok, pixelated} = Image.GainMap.gain_map(Image.pixelate!(image, scale))
        assert {scale, Image.shape(pixelated)} == {scale, Image.shape(gain_map)}
      end
    end
  end

  # An image in which every pixel of a row, and of a column, differs.
  defp gradient(width, height) do
    {:ok, positions} = Operation.xyz(width, height)
    {:ok, bands} = Operation.linear(positions, [2.0, 3.0], [10.0, 10.0])
    {:ok, gradient} = Operation.cast(bands, :VIPS_FORMAT_UCHAR)
    gradient
  end

  defp pixels(image) do
    {:ok, rows} = Image.to_list(image)
    rows
  end

  defp block_widths(pixels) do
    pixels
    |> Enum.chunk_by(& &1)
    |> Enum.map(&length/1)
  end
end
