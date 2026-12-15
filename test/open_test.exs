defmodule Image.OpenTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  describe "Image.open/2 from binaries" do
    test "opens a JPEG binary" do
      binary = File.read!(image_path("Kip_small.jpg"))
      assert {:ok, %Vimage{}} = Image.open(binary)
    end

    test "opens a PNG binary" do
      binary = File.read!(image_path("penguin_with_alpha.png"))
      assert {:ok, %Vimage{} = image} = Image.open(binary)
      assert Image.has_alpha?(image)
    end

    test "opens a WEBP binary" do
      binary = File.read!(image_path("animated.webp"))
      assert {:ok, %Vimage{}} = Image.open(binary)
    end

    test "opens a GIF binary" do
      binary = File.read!(image_path("animated.gif"))
      assert {:ok, %Vimage{}} = Image.open(binary)
    end

    test "opens a TIFF binary" do
      binary = File.read!(image_path("video_image.tif"))
      assert {:ok, %Vimage{}} = Image.open(binary)
    end

    test "opens an SVG binary" do
      svg = "<svg width=\"10\" height=\"10\"><rect width=\"10\" height=\"10\"/></svg>"
      assert {:ok, %Vimage{} = image} = Image.open(svg)
      assert Image.width(image) == 10
    end

    test "an image data failure reports the entry point that was called" do
      blob = :binary.copy(<<0xFF, 0xD8, 0xFF>>, 40)

      assert {:error, %Image.Error{operation: :open, path: nil}} = Image.open(blob)
      assert {:error, %Image.Error{operation: :from_binary, path: nil}} = Image.from_binary(blob)
    end

    test "opens a GIF89a binary" do
      image = Image.new!(4, 4, color: :red)
      {:ok, binary} = Image.write(image, :memory, suffix: ".gif")
      assert <<"GIF89a", _::binary>> = binary
      assert {:ok, %Vimage{}} = Image.open(binary)
    end

    test "opens a GIF87a binary" do
      image = Image.new!(4, 4, color: :red)
      {:ok, <<"GIF89a", rest::binary>>} = Image.write(image, :memory, suffix: ".gif")
      assert {:ok, %Vimage{}} = Image.open(<<"GIF87a", rest::binary>>)
    end

    # The signatures are recognised whatever libvips was built with; only
    # decoding needs the codec. A binary that is not recognised is taken
    # for a file path, which fails with :enoent.
    test "a JPEG XL or JPEG 2000 binary is opened as image data, not as a path" do
      for binary <- jpeg_xl_binaries() ++ jpeg_2000_binaries() do
        case Image.open(binary) do
          {:ok, %Vimage{}} -> :ok
          {:error, %Image.Error{} = error} -> assert %{path: nil, operation: :open} = error
        end
      end
    end

    # A HEIC header opens without an HEVC decoder, so each test reads a
    # pixel: only decoding shows the codec is there.
    @tag :heic
    test "opens a HEIC binary, path and stream" do
      path = capability_path("sample.heic")

      assert {:ok, from_binary} = Image.open(File.read!(path))
      assert {:ok, from_path} = Image.open(path)
      assert {:ok, from_stream} = Image.open(File.stream!(path, 64))

      for image <- [from_binary, from_path, from_stream] do
        assert_sample_pixels(image)
      end
    end

    @tag :heic
    test "opens HEIC files with the mif1 and heic brands" do
      for {file, shape} <- [{"sample1.heic", {1440, 960, 3}}, {"aircraft.HEIC", {4032, 3024, 3}}] do
        binary = File.read!(image_path(file))
        assert {:ok, image} = Image.open(binary)
        assert Image.shape(image) == shape
        assert {:ok, [_red, _green, _blue]} = Image.get_pixel(image, 100, 100)
      end
    end

    @tag :jxl
    test "opens a JPEG XL codestream and a JPEG XL container" do
      for binary <- jpeg_xl_binaries() do
        assert {:ok, image} = Image.open(binary)
        assert_sample_pixels(image)
        assert {:ok, shrunk} = Image.open(binary, shrink: fn _header -> 2 end)
        assert Image.shape(shrunk) == {16, 16, 3}
      end
    end

    @tag :jp2
    test "opens a JPEG 2000 codestream and a JP2 container" do
      for binary <- jpeg_2000_binaries() do
        assert {:ok, image} = Image.open(binary)
        assert_sample_pixels(image)
        assert {:ok, shrunk} = Image.open(binary, shrink: fn _header -> 2 end)
        assert Image.shape(shrunk) == {16, 16, 3}
      end
    end

    test "opens an SVG binary with an <?xml prefix" do
      svg = """
      <?xml version="1.0" encoding="UTF-8"?>
      <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">
        <rect width="10" height="10" fill="blue"/>
      </svg>
      """

      assert {:ok, %Vimage{}} = Image.open(svg)
    end
  end

  describe "Image.open/2 from paths and streams" do
    test "opens a path with options" do
      assert {:ok, %Vimage{}} = Image.open(image_path("Kip_small.jpg"), access: :sequential)
    end

    test "returns an error for a non-existent path" do
      assert {:error, %Image.Error{reason: :enoent}} = Image.open("no/such/image.jpg")
    end

    test "open!/2 raises the same reason open/2 returns" do
      path = "/no/such/file.jpg"
      {:error, returned} = Image.open(path)

      raised = assert_raise Image.Error, fn -> Image.open!(path) end

      assert raised.reason == returned.reason
      assert raised.reason == :enoent
      assert raised.path == path
    end

    test "returns an error for invalid open options" do
      assert {:error, %Image.Error{}} = Image.open(image_path("Kip_small.jpg"), access: :bogus)
    end

    test "opens a File.Stream created with a byte size" do
      assert {:ok, %Vimage{}} =
               image_path("Kip_small.jpg")
               |> File.stream!(2048)
               |> Image.open()
    end

    test "returns an error for a line-based File.Stream" do
      assert {:error, %Image.Error{message: message}} =
               image_path("Kip_small.jpg")
               |> File.stream!()
               |> Image.open()

      assert message =~ "must specify the number of bytes"
    end

    test "opens a plain enumerable stream" do
      stream =
        image_path("Kip_small.jpg")
        |> File.stream!(2048)
        |> Stream.map(& &1)

      assert {:ok, %Vimage{}} = Image.open(stream)
    end

    test "returns a structured error when a stream is not an image" do
      assert {:error, %Image.Error{} = error} = Image.open(File.stream!("mix.exs", 2048))
      assert error.operation == :open
      assert error.path == nil
      assert is_binary(error.reason)
    end

    test "opens a path with embedded loader options" do
      path = image_path("Kip_small.jpg") <> "[shrink=2]"
      assert {:ok, %Vimage{}} = Image.open(path)
    end

    test "opening a non-image file returns a wrapped error" do
      assert {:error, %Image.Error{}} = Image.open("mix.exs")
    end
  end

  describe "Image.open/2 and from_binary/2 with a :shrink function" do
    test "the function sees the original size, and a JPEG is shrunk as libvips thumbnail does" do
      path = image_path("Hong-Kong-2015-07-1998.jpg")
      {width, height, _bands} = Image.shape(Image.open!(path))
      parent = self()

      shrink = fn header ->
        send(parent, {:header, Image.width(header), Image.height(header)})
        8
      end

      assert {:ok, image} = Image.open(path, shrink: shrink)
      assert_received {:header, ^width, ^height}

      # A factor of 8 leaves a factor of 2 after a shrink by 4.
      assert Image.shape(image) == Image.shape(Image.open!(path, shrink: 4))
    end

    test "chooses 8, 4, 2 or no shrink for a JPEG by the factor" do
      binary = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))

      for {factor, shrink} <- [{1, 1}, {3.9, 1}, {4, 2}, {7.5, 2}, {8, 4}, {16, 8}, {100, 8}] do
        {:ok, image} = Image.from_binary(binary, shrink: fn _header -> factor end)
        {:ok, expected} = Image.from_binary(binary, shrink: shrink)
        assert {factor, Image.shape(image)} == {factor, Image.shape(expected)}
      end
    end

    test "decodes a WebP at the reduced size" do
      path = image_path("puppy.webp")
      {width, height, _bands} = Image.shape(Image.open!(path))

      assert {:ok, image} = Image.open(path, shrink: fn _header -> 4 end)
      assert_in_delta Image.width(image), width / 4, 1
      assert_in_delta Image.height(image), height / 4, 1
    end

    test "opens other formats whole" do
      path = image_path("penguin_with_alpha.png")

      assert {:ok, image} = Image.open(path, shrink: fn _header -> 8 end)
      assert Image.shape(image) == Image.shape(Image.open!(path))
    end

    test "reads a stream once and opens it shrunk" do
      path = image_path("Hong-Kong-2015-07-1998.jpg")

      assert {:ok, image} = Image.open(File.stream!(path, 2048), shrink: fn _header -> 4 end)
      assert Image.shape(image) == Image.shape(Image.open!(path, shrink: 2))
    end

    test "shrinks the gain map of an UltraHDR image with it" do
      path = image_path("gain_map_pixel_10_pro.jpg")

      assert {:ok, image} = Image.open(path, shrink: fn _header -> 8 end)
      assert Image.shape(image) == Image.shape(Image.open!(path, shrink: 4))
      assert Image.GainMap.gain_map?(image)
    end

    test "returns an error when the function does not return a positive number" do
      path = image_path("Kip_small.jpg")

      for value <- [:big, nil, 0, -2] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:shrink, ^value}}} =
                 Image.open(path, shrink: fn _header -> value end)
      end
    end
  end

  describe "Image.from_binary/2 and from_svg/2" do
    test "from_binary/2 returns an image for valid image data" do
      binary = File.read!(image_path("Kip_small.jpg"))
      assert {:ok, %Vimage{}} = Image.from_binary(binary)
    end

    test "a binary or a stream opened with access: :sequential is decoded as it is read" do
      binary = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))
      cut = binary_part(binary, 0, div(byte_size(binary) * 95, 100))

      for open <- [&Image.from_binary(cut, &1), &Image.open([cut], &1)] do
        # The first pixel decodes before the cut is reached, which only
        # happens when the image is read in order.
        {:ok, sequential} = open.(access: :sequential, fail_on: :error)
        assert {:ok, _pixel} = Vix.Vips.Operation.getpoint(sequential, 0, 0)

        {:ok, random} = open.(fail_on: :error)
        assert {:error, _reason} = Vix.Vips.Operation.getpoint(random, 0, 0)
      end
    end

    test "from_binary/2 returns an error for garbage data" do
      assert {:error, %Image.Error{}} = Image.from_binary(<<1, 2, 3, 4>>)
    end

    test "from_binary!/2 returns an image" do
      binary = File.read!(image_path("penguin_with_alpha.png"))
      assert %Vimage{} = Image.from_binary!(binary)
    end

    test "from_binary!/2 raises for garbage data" do
      assert_raise Image.Error, fn ->
        Image.from_binary!(<<1, 2, 3, 4>>)
      end
    end

    test "from_svg/2 returns an image for a valid SVG string" do
      svg = "<svg width=\"12\" height=\"8\"><rect width=\"12\" height=\"8\"/></svg>"
      assert {:ok, %Vimage{} = image} = Image.from_svg(svg)
      assert Image.shape(image) == {12, 8, 4}
    end

    test "from_svg/2 returns an error for invalid SVG" do
      assert {:error, %Image.Error{}} = Image.from_svg("this is not svg")
    end

    test "from_svg!/2 raises for invalid SVG" do
      assert_raise Image.Error, fn ->
        Image.from_svg!("this is not svg")
      end
    end

    test "from_svg!/1 returns an image" do
      svg = """
      <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">
        <rect width="10" height="10" fill="green"/>
      </svg>
      """

      assert %Vimage{} = Image.from_svg!(svg)
    end
  end

  describe "Image.open/2 from an invalid source" do
    test "returns :invalid_argument" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :open}} = Image.open(nil)
      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.open(%{})
    end
  end

  # Each is a 16x16 image of rgb(200, 120, 40): the codestream form and
  # the container form of each format.
  defp jpeg_xl_binaries do
    [capability_sample("sample.jxl"), File.read!(image_path("jpeg_xl_container.jxl"))]
  end

  defp jpeg_2000_binaries do
    [File.read!(image_path("jpeg_2000_codestream.j2k")), capability_sample("sample.jp2")]
  end

  defp capability_sample(file) do
    file
    |> capability_path()
    |> File.read!()
  end

  defp capability_path(file) do
    Application.app_dir(:image, ["priv", "capability", file])
  end

  # The HEIC and JPEG XL samples are lossy, so each band may be a few
  # levels off.
  defp assert_sample_pixels(image) do
    assert Image.shape(image) == {16, 16, 3}
    assert {:ok, pixel} = Image.get_pixel(image, 8, 8)

    for {actual, expected} <- Enum.zip(pixel, [200, 120, 40]) do
      assert abs(actual - expected) <= 3, "pixel #{inspect(pixel)} is not rgb(200, 120, 40)"
    end
  end
end
