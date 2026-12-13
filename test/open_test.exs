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
end
