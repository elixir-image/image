defmodule Image.YUVTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  # An 8x6 image means all encodings subsample evenly:
  # :C444 planes are 48 bytes each, :C422 U/V planes are
  # 24 bytes and :C420 U/V planes are 12 bytes.
  @width 8
  @height 6
  @y_bytes @width * @height

  setup do
    Temp.track!()
    dir = Temp.mkdir!()

    image = Image.new!(@width, @height, color: [200, 30, 90])
    {:ok, %{dir: dir, image: image}}
  end

  test "Opening an .YUV image, convert to RGB then back to YUV" do
    raw_yuv_file = image_path("image.yuv")
    {:ok, binary} = File.read(raw_yuv_file)

    assert {:ok, rgb_image} = Image.YUV.new_from_binary(binary, 1920, 1080, :C420, :bt601)
    assert {:ok, _yuv} = Image.YUV.to_yuv(rgb_image, :C420, :bt601)
    assert {:ok, _yuv} = Image.YUV.to_yuv(rgb_image, :C420, :bt709)
    assert {:ok, _yuv} = Image.YUV.to_yuv(rgb_image, :C422, :bt601)
    assert {:ok, _yuv} = Image.YUV.to_yuv(rgb_image, :C444, :bt709)
  end

  describe "round-trip accuracy" do
    # Regression: the encoder used studio-swing (limited range)
    # coefficients while the decoder used full-range inverses, so
    # round trips compressed colors toward grey (for example
    # [200, 30, 90] returned as [173, 24, 76]). Both directions now
    # use studio-swing coefficients.
    test "encode then decode returns close to the original color" do
      for color <- [[200, 30, 90], [10, 250, 128], [255, 255, 255], [0, 0, 0]],
          colorspace <- [:bt601, :bt709],
          encoding <- [:C444, :C420] do
        image = Image.new!(8, 8, color: color)
        {:ok, binary} = Image.YUV.write_to_binary(image, encoding, colorspace)
        {:ok, round_tripped} = Image.YUV.new_from_binary(binary, 8, 8, encoding, colorspace)
        result = Image.get_pixel!(round_tripped, 4, 4)

        for {expected, actual} <- Enum.zip(color, result) do
          assert abs(expected - actual) <= 3,
                 "#{inspect(colorspace)}/#{inspect(encoding)} " <>
                   "round trip of #{inspect(color)} returned #{inspect(result)}"
        end
      end
    end

    test "each range round trips within itself" do
      for range <- [:limited, :full],
          color <- [[200, 30, 90], [10, 250, 128], [255, 255, 255], [0, 0, 0]],
          colorspace <- [:bt601, :bt709],
          encoding <- [:C444, :C420] do
        image = Image.new!(8, 8, color: color)
        {:ok, binary} = Image.YUV.write_to_binary(image, encoding, colorspace, range)

        {:ok, round_tripped} =
          Image.YUV.new_from_binary(binary, 8, 8, encoding, colorspace, range)

        result = Image.get_pixel!(round_tripped, 4, 4)

        for {expected, actual} <- Enum.zip(color, result) do
          assert abs(expected - actual) <= 3,
                 "#{inspect(range)}/#{inspect(colorspace)}/#{inspect(encoding)} " <>
                   "round trip of #{inspect(color)} returned #{inspect(result)}"
        end
      end
    end

    test "the range argument defaults to :limited" do
      image = Image.new!(8, 8, color: [200, 30, 90])

      {:ok, default_binary} = Image.YUV.write_to_binary(image, :C444, :bt601)
      {:ok, limited_binary} = Image.YUV.write_to_binary(image, :C444, :bt601, :limited)

      assert default_binary == limited_binary
    end

    test "full range uses the whole 0..255 luma range while limited clips to 16..235" do
      white = Image.new!(4, 4, color: [255, 255, 255])

      {:ok, <<full_y::8, _::binary>>} = Image.YUV.write_to_binary(white, :C444, :bt601, :full)
      {:ok, <<limited_y::8, _::binary>>} = Image.YUV.write_to_binary(white, :C444, :bt601, :limited)

      assert full_y == 255
      assert limited_y == 235
    end

    test "decoding with the wrong range shifts the result" do
      image = Image.new!(8, 8, color: [200, 30, 90])
      {:ok, binary} = Image.YUV.write_to_binary(image, :C444, :bt601, :full)

      # Decoding full-range data as limited-range must not round-trip cleanly.
      {:ok, mismatched} = Image.YUV.new_from_binary(binary, 8, 8, :C444, :bt601, :limited)
      [r, _g, _b] = Image.get_pixel!(mismatched, 4, 4)

      assert abs(r - 200) > 5
    end
  end

  describe "valid_encodings/0 and valid_colorspaces/0" do
    test "returns the supported encodings" do
      assert Image.YUV.valid_encodings() == [:C444, :C422, :C420]
    end

    test "returns the supported colorspaces" do
      assert Image.YUV.valid_colorspaces() == [:bt601, :bt709]
    end
  end

  describe "write_to_binary/3" do
    test "writes :C444 with the full plane sizes", %{image: image} do
      assert {:ok, binary} = Image.YUV.write_to_binary(image, :C444, :bt601)
      assert byte_size(binary) == @y_bytes * 3
    end

    test "writes :C422 with half-width U/V planes", %{image: image} do
      assert {:ok, binary} = Image.YUV.write_to_binary(image, :C422, :bt601)
      assert byte_size(binary) == @y_bytes + 2 * div(@width, 2) * @height
    end

    test "writes :C420 with half-width, half-height U/V planes", %{image: image} do
      assert {:ok, binary} = Image.YUV.write_to_binary(image, :C420, :bt601)
      assert byte_size(binary) == @y_bytes + 2 * div(@width, 2) * div(@height, 2)
    end

    test "supports the :bt709 colorspace", %{image: image} do
      assert {:ok, bt601} = Image.YUV.write_to_binary(image, :C444, :bt601)
      assert {:ok, bt709} = Image.YUV.write_to_binary(image, :C444, :bt709)
      assert byte_size(bt601) == byte_size(bt709)
      refute bt601 == bt709
    end
  end

  describe "new_from_binary/5 round trips" do
    for encoding <- [:C444, :C422, :C420], colorspace <- [:bt601, :bt709] do
      test "round trips #{inspect(encoding)} in #{inspect(colorspace)}", %{image: image} do
        encoding = unquote(encoding)
        colorspace = unquote(colorspace)

        assert {:ok, binary} = Image.YUV.write_to_binary(image, encoding, colorspace)

        assert {:ok, round_tripped} =
                 Image.YUV.new_from_binary(binary, @width, @height, encoding, colorspace)

        assert Image.shape(round_tripped) == {@width, @height, 3}
        assert Image.colorspace(round_tripped) == :srgb
      end
    end

    test "decoding is deterministic", %{image: image} do
      assert {:ok, binary} = Image.YUV.write_to_binary(image, :C444, :bt601)
      assert {:ok, image_1} = Image.YUV.new_from_binary(binary, @width, @height, :C444, :bt601)
      assert {:ok, image_2} = Image.YUV.new_from_binary(binary, @width, @height, :C444, :bt601)

      assert Image.get_pixel!(image_1, 4, 3) == Image.get_pixel!(image_2, 4, 3)
    end
  end

  describe "new_from_binary/5 error cases" do
    test "returns an error for a short :C444 binary" do
      binary = :binary.copy(<<128>>, @y_bytes)

      assert {:error,
              %Image.Error{
                reason: :invalid_yuv_data,
                value: :C444,
                message: "Could not decode raw YUV data as 4:4:4"
              }} =
               Image.YUV.new_from_binary(binary, @width, @height, :C444, :bt601)
    end

    test "returns an error for a short :C422 binary" do
      binary = :binary.copy(<<128>>, @y_bytes)

      assert {:error,
              %Image.Error{
                reason: :invalid_yuv_data,
                value: :C422,
                message: "Could not decode raw YUV data as 4:2:2"
              }} =
               Image.YUV.new_from_binary(binary, @width, @height, :C422, :bt601)
    end

    test "returns an error for a short :C420 binary" do
      binary = :binary.copy(<<128>>, 10)

      assert {:error,
              %Image.Error{
                reason: :invalid_yuv_data,
                value: :C420,
                message: "Could not decode raw YUV data as 4:2:0"
              }} =
               Image.YUV.new_from_binary(binary, @width, @height, :C420, :bt601)
    end

    test "returns an error for an over-long binary" do
      binary = :binary.copy(<<128>>, @y_bytes * 3 + 1)

      assert {:error, %Image.Error{}} =
               Image.YUV.new_from_binary(binary, @width, @height, :C444, :bt601)
    end
  end

  describe "write_to_file/4 and new_from_file/5" do
    test "round trips via the file system", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".yuv", basedir: dir)

      assert :ok = Image.YUV.write_to_file(image, path, :C420, :bt601)
      assert File.stat!(path).size == @y_bytes + 2 * div(@width, 2) * div(@height, 2)

      assert {:ok, read_back} = Image.YUV.new_from_file(path, @width, @height, :C420, :bt601)
      assert Image.shape(read_back) == {@width, @height, 3}
    end

    test "returns an Image.Error for a missing file" do
      assert {:error, %Image.Error{reason: :enoent, operation: :yuv_new_from_file}} =
               Image.YUV.new_from_file("no/such/file.yuv", @width, @height, :C444, :bt601)
    end
  end

  describe "to_yuv/3 and encode/2" do
    test "returns three planes of the correct size for :C444", %{image: image} do
      assert {:ok, [y, u, v]} = Image.YUV.to_yuv(image, :C444, :bt601)
      assert byte_size(y) == @y_bytes
      assert byte_size(u) == @y_bytes
      assert byte_size(v) == @y_bytes
    end

    test "returns subsampled planes for :C422", %{image: image} do
      assert {:ok, [y, u, v]} = Image.YUV.to_yuv(image, :C422, :bt709)
      assert byte_size(y) == @y_bytes
      assert byte_size(u) == div(@width, 2) * @height
      assert byte_size(v) == div(@width, 2) * @height
    end

    test "returns subsampled planes for :C420", %{image: image} do
      assert {:ok, [y, u, v]} = Image.YUV.to_yuv(image, :C420, :bt601)
      assert byte_size(y) == @y_bytes
      assert byte_size(u) == div(@width, 2) * div(@height, 2)
      assert byte_size(v) == div(@width, 2) * div(@height, 2)
    end
  end

  describe "decode/4 and to_rgb/5" do
    test "decodes planes and converts them to an RGB image", %{image: image} do
      assert {:ok, binary} = Image.YUV.write_to_binary(image, :C422, :bt601)
      assert {:ok, [_y, _u, _v] = planes} = Image.YUV.decode(binary, @width, @height, :C422)

      assert {:ok, rgb} = Image.YUV.to_rgb(planes, @width, @height, :C422, :bt601)
      assert Image.shape(rgb) == {@width, @height, 3}
      assert Image.colorspace(rgb) == :srgb
    end

    test "returns an error tuple for a truncated binary" do
      assert {:error, %Image.Error{}} = Image.YUV.decode(<<0, 1, 2>>, @width, @height, :C444)
    end
  end
end
