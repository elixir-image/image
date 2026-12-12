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

    test "gives each block the mean color of its pixels" do
      image = noise(96, 60)
      pixels = pixels(image)

      # Whole blocks of 12 pixels, then blocks of 96 / 7 = 13.7 by 60 / 4.
      for {columns, rows, scale, tolerance} <- [{8, 5, 1 / 12, 1.0}, {7, 4, 1 / 14, 5.0}] do
        blocks = pixels(Image.pixelate!(image, scale))

        for column <- 0..(columns - 1), row <- 0..(rows - 1) do
          {left, right} = {column * 96 / columns, (column + 1) * 96 / columns}
          {top, bottom} = {row * 60 / rows, (row + 1) * 60 / rows}
          [color | _] = at(blocks, (left + right) / 2, (top + bottom) / 2)
          assert_in_delta color, mean(pixels, {left, right}, {top, bottom}), tolerance
        end
      end
    end

    # Each of these sizes once read the rows or columns one pixel off.
    test "averages the pixels of the block itself at every size" do
      for {width, height, scale} <- [{864, 576, 1 / 10}, {400, 30, 29 / 400}, {640, 20, 91 / 640}] do
        columns = round(width * scale)
        rows = round(height * scale)
        {:ok, positions} = Operation.xyz(width, height)
        {:ok, positions} = Operation.cast(positions, :VIPS_FORMAT_FLOAT)
        blocks = Image.pixelate!(positions, scale)

        for column <- 0..(columns - 1)//7, row <- 0..(rows - 1)//5 do
          x = (column + 0.5) * width / columns
          y = (row + 0.5) * height / rows
          {:ok, [mean_x, mean_y]} = Operation.getpoint(blocks, trunc(x), trunc(y))
          assert_in_delta mean_x, x - 0.5, 0.15
          assert_in_delta mean_y, y - 0.5, 0.15
        end
      end
    end

    test "takes no color from outside a block" do
      {:ok, halves} = Image.join([Image.new!(40, 40, color: 0), Image.new!(40, 40, color: 255)])

      assert Image.pixelate!(halves, 1 / 20)
             |> pixels()
             |> Enum.concat()
             |> Enum.uniq()
             |> Enum.sort() == [[0, 0, 0], [255, 255, 255]]
    end

    test "weighs colors by their opacity" do
      {:ok, halves} =
        Image.join(
          [
            Image.new!(10, 20, color: [200, 0, 0, 255]),
            Image.new!(10, 20, color: [0, 0, 250, 0])
          ],
          across: 2
        )

      [red, 0, 0, alpha] = Image.get_pixel!(Image.pixelate!(halves, 1 / 20), 10, 10)
      assert_in_delta red, 200, 1
      assert_in_delta alpha, 127.5, 1
    end

    test "pixelates an image opened for sequential access" do
      path = image_path("Hong-Kong-2015-07-1998.jpg")
      sequential = Image.pixelate!(Image.open!(path, access: :sequential), 1 / 30)
      random = Image.pixelate!(Image.open!(path), 1 / 30)

      assert Image.write!(sequential, :memory, suffix: ".png") ==
               Image.write!(random, :memory, suffix: ".png")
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

  defp noise(width, height) do
    {:ok, noise} = Operation.gaussnoise(width, height, sigma: 60.0, mean: 128.0, seed: 7)
    {:ok, noise} = Operation.cast(noise, :VIPS_FORMAT_UCHAR)
    noise
  end

  defp at(rows, x, y) do
    rows
    |> Enum.at(trunc(y))
    |> Enum.at(trunc(x))
  end

  # The mean of the first band, each pixel weighted by the part of it inside.
  defp mean(rows, {left, right}, {top, bottom}) do
    weighted =
      for {row, y} <- Enum.with_index(rows),
          {[value | _], x} <- Enum.with_index(row),
          weight = overlap(x, left, right) * overlap(y, top, bottom),
          weight > 0 do
        {value * weight, weight}
      end

    {values, weights} = Enum.unzip(weighted)
    Enum.sum(values) / Enum.sum(weights)
  end

  defp overlap(position, from, to) do
    max(min(position + 1, to) - max(position, from), 0)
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
