defmodule Image.WriteTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Image.Options.Write
  alias Vix.Vips.Image, as: Vimage

  setup do
    {:ok, image} = Image.new(4, 4, color: :red)
    {:ok, alpha_image} = Image.new(4, 4, color: [255, 0, 0, 255])
    {:ok, image: image, alpha_image: alpha_image}
  end

  describe "write/3 format-specific options" do
    test "writes a GIF with the :effort option" do
      # Regression: conform_effort/2 had no clause for GIF although the
      # option is documented and admitted for GIF writes.
      image = Image.new!(10, 10, color: :red)

      assert {:ok, _binary} = Image.write(image, :memory, suffix: ".gif", effort: 7)
    end

    test "writing to a File.Stream infers the suffix from the path" do
      # Regression: the README streaming example failed because an
      # explicit :suffix was required even when the File.Stream path
      # carried a usable extension.
      Temp.track!()
      dir = Temp.mkdir!()
      out_path = Path.join(dir, "streamed.jpg")
      image = Image.new!(10, 10, color: :red)

      assert {:ok, _} = Image.write(image, File.stream!(out_path))
      assert File.exists?(out_path)
    end

    test "writing to an extensionless File.Stream still requires :suffix" do
      Temp.track!()
      dir = Temp.mkdir!()
      out_path = Path.join(dir, "streamed_noext")
      image = Image.new!(10, 10, color: :red)

      assert {:error, %Image.Error{}} = Image.write(image, File.stream!(out_path))
      assert {:ok, _} = Image.write(image, File.stream!(out_path), suffix: ".png")
    end

    test "writes a PNG, WEBP, and GIF with boundary :effort values" do
      image = Image.new!(10, 10, color: :red)

      for suffix <- [".png", ".webp", ".gif"], effort <- [1, 10] do
        assert {:ok, _binary} = Image.write(image, :memory, suffix: suffix, effort: effort)
      end
    end
  end

  describe "write/3 :lossy and :chroma_subsampling options" do
    setup do
      %{
        hk: Image.open!(Image.TestSupport.image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test ":chroma_subsampling on JPEG controls chroma layout", %{hk: image} do
      {:ok, off} =
        Image.write(image, :memory, suffix: ".jpg", quality: 75, chroma_subsampling: :off)

      {:ok, default} = Image.write(image, :memory, suffix: ".jpg", quality: 75)

      # 4:4:4 (off) keeps full chroma resolution → file is larger
      # than the libvips default (which sub-samples at q=75).
      assert byte_size(off) > byte_size(default)
    end

    test ":chroma_subsampling :auto / :on / :off all valid on JPEG", %{hk: image} do
      for mode <- [:auto, :on, :off] do
        assert {:ok, _bytes} =
                 Image.write(image, :memory, suffix: ".jpg", chroma_subsampling: mode)
      end
    end

    test ":chroma_subsampling rejected on PNG", %{hk: image} do
      assert {:error, %Image.Error{}} =
               Image.write(image, :memory, suffix: ".png", chroma_subsampling: :on)
    end

    test ":lossy true/false on WebP toggles lossless wire format", %{hk: image} do
      {:ok, lossy} = Image.write(image, :memory, suffix: ".webp", quality: 75, lossy: true)

      {:ok, lossless} = Image.write(image, :memory, suffix: ".webp", quality: 75, lossy: false)

      # Lossless is dramatically larger than lossy.
      assert byte_size(lossless) > byte_size(lossy) * 2
    end

    test ":lossy rejected on JPEG", %{hk: image} do
      assert {:error, %Image.Error{}} = Image.write(image, :memory, suffix: ".jpg", lossy: true)
    end

    test ":quality sets the palette quantisation of a lossy PNG and nothing else", %{hk: image} do
      {:ok, small} = Image.thumbnail(image, 200)

      palette_size = fn png ->
        {position, _length} = :binary.match(png, "PLTE")
        <<length::32>> = binary_part(png, position - 4, 4)
        div(length, 3)
      end

      {:ok, low} = Image.write(small, :memory, suffix: ".png", lossy: true, quality: 10)
      {:ok, high} = Image.write(small, :memory, suffix: ".png", lossy: true, quality: 100)
      assert palette_size.(low) < palette_size.(high)

      {:ok, full} = Image.write(small, :memory, suffix: ".png")
      {:ok, full_with_quality} = Image.write(small, :memory, suffix: ".png", quality: 10)
      assert full == full_with_quality
    end
  end

  describe "minimize_file_size option" do
    test "webp write sets min-size, metadata stripping and mixed encoding", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.webp", minimize_file_size: true)

      assert options[:"min-size"] == true
      assert options[:mixed] == true
      assert options[:keep] == [:VIPS_FOREIGN_KEEP_NONE] or options[:strip] == true
      refute Keyword.has_key?(options, :minimize_file_size)
    end

    test "heif write strips metadata", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.heif", minimize_file_size: true)

      assert options[:keep] == [:VIPS_FOREIGN_KEEP_NONE] or options[:strip] == true
      refute Keyword.has_key?(options, :minimize_file_size)
    end

    test "avif write strips metadata", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.avif", minimize_file_size: true)

      assert options[:keep] == [:VIPS_FOREIGN_KEEP_NONE] or options[:strip] == true
      refute Keyword.has_key?(options, :minimize_file_size)
    end

    test "minimize_file_size: false is accepted and removed for png, jpg and webp", %{
      image: image
    } do
      for suffix <- ["test.png", "test.jpg", "test.webp"] do
        assert {:ok, options} = Write.validate_options(image, suffix, minimize_file_size: false)
        refute Keyword.has_key?(options, :minimize_file_size)
      end
    end

    test "a minimized png actually writes", %{image: image} do
      assert {:ok, binary} =
               Image.write(image, :memory, suffix: ".png", minimize_file_size: true)

      assert is_binary(binary)
    end
  end

  describe "tiff options" do
    test "the :pyramid option is accepted for tiff images", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.tif", pyramid: true)
      assert options[:pyramid] == true
    end

    test "the :pyramid option is rejected for other image types", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Write.validate_options(image, "test.png", pyramid: true)
    end

    test ":compression writes a smaller tiff that reads back" do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, uncompressed} = Image.write(image, :memory, suffix: ".tif", compression: :none)

      for compression <- [:lzw, :deflate, :packbits, :jpeg, :webp] do
        assert {:ok, tiff} = Image.write(image, :memory, suffix: ".tif", compression: compression)
        assert byte_size(tiff) < byte_size(uncompressed)
        assert Image.shape(Image.from_binary!(tiff)) == Image.shape(image)
      end

      {:ok, low} = Image.write(image, :memory, suffix: ".tif", compression: :jpeg, quality: 20)
      {:ok, high} = Image.write(image, :memory, suffix: ".tif", compression: :jpeg, quality: 90)
      assert byte_size(low) < byte_size(high)
    end

    test ":compression maps every tiff compression to its libvips enum", %{image: image} do
      for compression <- [:none, :lzw, :deflate, :jpeg, :packbits, :webp, :zstd, :jp2k] do
        assert {:ok, options} = Write.validate_options(image, "test.tif", compression: compression)
        name = compression |> Atom.to_string() |> String.upcase()
        assert options[:compression] == :"VIPS_FOREIGN_TIFF_COMPRESSION_#{name}"
      end
    end

    test ":ccittfax4 writes a one-band image at one bit, and returns an error for colour" do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, grey} = Image.to_colorspace(image, :bw)

      assert {:ok, tiff} = Image.write(grey, :memory, suffix: ".tif", compression: :ccittfax4)
      assert Image.shape(Image.from_binary!(tiff)) == {300, 328, 1}

      assert {:error, %Image.Error{}} =
               Image.write(image, :memory, suffix: ".tif", compression: :ccittfax4)
    end

    test "an unknown tiff compression is rejected, and :lzw for other image types", %{
      image: image
    } do
      for compression <- [:bogus, "lzw", nil, 6] do
        assert {:error, %Image.Error{reason: :invalid_option}} =
                 Image.write(image, :memory, suffix: ".tif", compression: compression)
      end

      assert {:error, %Image.Error{reason: :invalid_option}} =
               Write.validate_options(image, "test.png", compression: :lzw)
    end
  end

  describe "icc_profile option" do
    test "a known inbuilt profile is accepted", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.jpg", icc_profile: :srgb)
      assert options[:profile] == "srgb"
      refute Keyword.has_key?(options, :icc_profile)
    end

    test "an unknown profile path is rejected", %{image: image} do
      assert {:error, %Image.Error{}} =
               Write.validate_options(image, "test.jpg", icc_profile: "no/such/profile.icc")
    end
  end

  describe "gif options" do
    test "the :interframe_maxerror option is accepted for gif images", %{image: image} do
      assert {:ok, options} =
               Write.validate_options(image, "test.gif", interframe_maxerror: 10)

      assert options[:interframe_maxerror] == 10
    end

    test "an out of range :interframe_maxerror is rejected", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Write.validate_options(image, "test.gif", interframe_maxerror: 33)
    end
  end

  describe "lossy option" do
    test "avif maps :lossy to :lossless", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.avif", lossy: true)
      assert options[:lossless] == false

      assert {:ok, options} = Write.validate_options(image, "test.avif", lossy: false)
      assert options[:lossless] == true
    end

    test "png maps :lossy to :palette", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.png", lossy: true)
      assert options[:palette] == true

      assert {:ok, options} = Write.validate_options(image, "test.png", lossy: false)
      assert options[:palette] == false
    end
  end

  describe "effort option" do
    test "heif and avif effort is rebased to 0..9", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.heif", effort: 5)
      assert options[:effort] == 4

      assert {:ok, options} = Write.validate_options(image, "test.avif", effort: 1)
      assert options[:effort] == 0
    end
  end

  describe "heif and avif compression option" do
    test "heif compression atoms map to vips enums", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.heif", compression: :hevc)
      assert options[:compression] == :VIPS_FOREIGN_HEIF_COMPRESSION_HEVC
    end

    test "avif compression atoms map to vips enums", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.avif", compression: :avc)
      assert options[:compression] == :VIPS_FOREIGN_HEIF_COMPRESSION_AVC
    end
  end

  describe "background option" do
    test "background is resolved to a pixel for an image without alpha", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.png", background: :white)
      assert options[:background] == [255, 255, 255]
    end

    test "background has the alpha band stripped for an image with alpha", %{
      alpha_image: alpha_image
    } do
      assert {:ok, options} =
               Write.validate_options(alpha_image, "test.png", background: :white)

      assert options[:background] == [255, 255, 255]
    end

    test "an invalid background is rejected", %{image: image} do
      # The specific resolution error is passed through, carrying the
      # underlying Color error as its reason.
      assert {:error, %Image.Error{message: "Invalid background color" <> _}} =
               Write.validate_options(image, "test.png", background: "no-such-color")
    end

    test "background :average resolves to the image average", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.png", background: :average)
      assert options[:background] == [255, 0, 0]
    end
  end

  describe "image type determination" do
    test "a path without an extension and no :suffix is an error", %{image: image} do
      assert {:error, %Image.Error{}} = Write.validate_options(image, "no_extension", [])
    end

    test "an unknown extension is an error", %{image: image} do
      assert {:error, %Image.Error{}} = Write.validate_options(image, "test.bmp", [])
    end
  end

  describe "Image.write/3 to paths" do
    setup do
      Temp.track!()
      dir = Temp.mkdir!()
      {:ok, %{dir: dir}}
    end

    setup do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, %{image: image}}
    end

    test "writes a jpeg with quality options", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".jpg", basedir: dir)

      assert {:ok, %Vimage{}} =
               Image.write(image, path, quality: 60, progressive: true, strip_metadata: true)

      assert File.exists?(path)
      assert {:ok, %Vimage{}} = Image.open(path)
    end

    test "writes a png with compression and effort options", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".png", basedir: dir)

      assert {:ok, %Vimage{}} = Image.write(image, path, compression: 9, effort: 3)
      assert File.exists?(path)
    end

    test "writes a webp with quality and effort options", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".webp", basedir: dir)

      assert {:ok, %Vimage{}} = Image.write(image, path, quality: 50, effort: 2)
      assert {:ok, %Vimage{}} = Image.open(path)
    end

    test "merges image-type grouped options", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".jpg", basedir: dir)

      assert {:ok, %Vimage{}} =
               Image.write(image, path, jpg: [quality: 40], png: [compression: 2])

      assert File.exists?(path)
    end

    test "returns an error for an unknown suffix", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".bogus", basedir: dir)

      assert {:error,
              %Image.Error{
                reason: :unknown_image_type,
                value: ".bogus",
                message: "Unknown image type \".bogus\""
              }} =
               Image.write(image, path)
    end

    test "returns an error for invalid write options", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".jpg", basedir: dir)
      assert {:error, %Image.Error{}} = Image.write(image, path, quality: "high")
    end

    test "write!/3 returns the image", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".png", basedir: dir)
      assert %Vimage{} = Image.write!(image, path)
    end

    test "write!/3 raises for an unknown suffix", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".bogus", basedir: dir)

      assert_raise Image.Error, fn ->
        Image.write!(image, path)
      end
    end

    test "returns a structured error when the path cannot be written", %{image: image} do
      assert {:error, %Image.Error{} = error} = Image.write(image, "/no/such/dir/out.png")
      assert error.operation == :write
      assert error.path == "/no/such/dir/out.png"
      assert is_binary(error.reason)
    end
  end

  describe "Image.write/3 to memory and streams" do
    setup do
      Temp.track!()
      dir = Temp.mkdir!()
      {:ok, %{dir: dir}}
    end

    setup do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, %{image: image}}
    end

    test "write!/3 raises the struct write/3 returned" do
      image = Image.new!(2, 2)
      {:error, returned} = Image.write(image, :memory, suffix: ".bogus")

      raised = assert_raise Image.Error, fn -> Image.write!(image, :memory, suffix: ".bogus") end

      assert raised.reason == returned.reason
      assert raised.path == nil
    end

    test "writes a jpeg to memory", %{image: image} do
      assert {:ok, <<0xFF, 0xD8, 0xFF, _::binary>>} =
               Image.write(image, :memory, suffix: ".jpg", quality: 50)
    end

    # In order to test errors from libvips, we create a JPEG with 70_000
    # pixels, which exceeds the JPEG dimension limit, so the encoder fails
    # after option validation has passed
    test "returns a structured error when the encoder fails" do
      wide = Image.new!(70_000, 2, color: :red)

      assert {:error, %Image.Error{} = error} = Image.write(wide, :memory, suffix: ".jpg")
      assert error.operation == :write
      assert error.path == nil
    end

    test "writes a png to memory", %{image: image} do
      assert {:ok, <<0x89, "PNG", _::binary>>} = Image.write(image, :memory, suffix: ".png")
    end

    test "writing to memory requires a suffix", %{image: image} do
      assert {:error, %Image.Error{reason: :missing_option, value: :suffix, message: message}} =
               Image.write(image, :memory, [])

      assert message =~ ":suffix must be provided"
    end

    test "writes to a File.Stream", %{image: image, dir: dir} do
      path = Temp.path!(suffix: ".png", basedir: dir)
      stream = File.stream!(path, 2048)

      assert {:ok, %Vimage{}} = Image.write(image, stream, suffix: ".png")
      assert {:ok, %Vimage{}} = Image.open(path)
    end

    test "writing to a stream with a path extension infers the suffix", %{
      image: image,
      dir: dir
    } do
      path = Temp.path!(suffix: ".png", basedir: dir)
      stream = File.stream!(path, 2048)

      assert {:ok, %Vimage{}} = Image.write(image, stream, [])
    end

    test "writing to an extensionless stream requires a suffix", %{image: image, dir: dir} do
      path = Temp.path!(basedir: dir)
      stream = File.stream!(path, 2048)

      assert {:error, %Image.Error{}} = Image.write(image, stream, [])
    end

    test "writing an unsupported band count to a stream returns an error", %{dir: dir} do
      {:ok, image} = Vix.Vips.Operation.black(4, 4, bands: 5)
      path = Path.join(dir, "gap_write_stream_error.jpg")
      stream = File.stream!(path, 2048)
      assert {:error, %Image.Error{}} = Image.write(image, stream, suffix: ".jpg")
    end
  end

  describe "Image.stream!/2" do
    setup do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, %{image: image}}
    end

    test "streams an image as an enumerable", %{image: image} do
      binary =
        image
        |> Image.stream!(suffix: ".jpg")
        |> Enum.into(<<>>)

      assert <<0xFF, 0xD8, 0xFF, _::binary>> = binary
      assert {:ok, %Vimage{}} = Image.from_binary(binary)
    end

    # Note that :buffer_size must be larger than the natural chunk
    # size emitted by libvips (64KiB). Values smaller than the natural
    # chunk size raise a MatchError in Image.buffer!/2.
    test "rebuffers the stream into :buffer_size chunks" do
      buffer_size = 100_000
      image = Image.open!(image_path("Singapore-2016-09-5887.jpg"))

      chunks =
        image
        |> Image.stream!(suffix: ".jpg", quality: 95, buffer_size: buffer_size)
        |> Enum.to_list()

      assert length(chunks) > 1
      {all_but_last, [last]} = Enum.split(chunks, -1)

      for chunk <- all_but_last do
        assert byte_size(chunk) == buffer_size
      end

      assert byte_size(last) <= buffer_size
      assert {:ok, %Vimage{}} = Image.from_binary(IO.iodata_to_binary(chunks))
    end

    test "raises when no suffix is provided", %{image: image} do
      assert_raise Image.Error, fn ->
        Image.stream!(image, [])
      end
    end

    test "buffer_size that evenly divides the binary" do
      image = Image.new!(4, 4, color: :red)

      chunks =
        image
        |> Image.stream!(suffix: ".png", buffer_size: 1)
        |> Enum.to_list()

      refute Enum.empty?(chunks)
      assert Enum.all?(chunks, &(byte_size(&1) == 1))
    end
  end

  describe "a nil :suffix" do
    test "is treated as not given" do
      image = Image.new!(2, 2)
      Temp.track!()
      path = Temp.path!(suffix: ".png")

      assert {:ok, _image} = Image.write(image, path, suffix: nil)

      assert {:error, %Image.Error{reason: :missing_option, value: :suffix}} =
               Image.write(image, :memory, suffix: nil)

      assert {:error, %Image.Error{reason: :missing_option, value: :suffix}} =
               Image.stream(image, suffix: nil)
    end
  end

  describe "JPEG XL options" do
    test "map to jxlsave options", %{image: image} do
      assert {:ok, options} =
               Write.validate_options(image, "test.jxl", quality: 90, effort: 10, lossy: false)

      assert options[:Q] == 90
      assert options[:effort] == 10
      assert options[:lossless] == true
    end

    test "minimize_file_size strips metadata", %{image: image} do
      assert {:ok, options} = Write.validate_options(image, "test.jxl", minimize_file_size: true)

      assert options[:keep] == [:VIPS_FOREIGN_KEEP_NONE]
      refute Keyword.has_key?(options, :minimize_file_size)
    end

    test "reject options that JPEG XL does not take", %{image: image} do
      for option <- [
            effort: 0,
            effort: 11,
            compression: :hevc,
            chroma_subsampling: :off,
            icc_profile: :p3
          ] do
        assert {:error, %Image.Error{reason: :invalid_option}} =
                 Write.validate_options(image, "test.jxl", [option])
      end
    end
  end

  describe "Image.write/3 as JPEG XL" do
    @describetag :jxl

    setup do
      {:ok, photo: Image.open!(image_path("Kip_small.jpg"))}
    end

    test "writes to a path, memory, a File.Stream and Image.stream!/2", %{photo: photo} do
      Temp.track!()
      dir = Temp.mkdir!()
      path = Path.join(dir, "photo.jxl")
      streamed_path = Path.join(dir, "streamed.jxl")

      assert {:ok, _image} = Image.write(photo, path)
      assert {:ok, memory} = Image.write(photo, :memory, suffix: ".jxl")
      assert {:ok, _image} = Image.write(photo, File.stream!(streamed_path))

      stream =
        photo
        |> Image.stream!(suffix: ".jxl")
        |> Enum.to_list()
        |> IO.iodata_to_binary()

      for binary <- [File.read!(path), memory, File.read!(streamed_path), stream] do
        assert {:ok, decoded} = Image.open(binary)
        assert Image.shape(decoded) == Image.shape(photo)
      end
    end

    test "a lossless image decodes to the same pixels, alpha included", %{photo: photo} do
      transparent = Image.open!(image_path("penguin_with_alpha.png"))

      for image <- [photo, transparent] do
        assert {:ok, binary} = Image.write(image, :memory, suffix: ".jxl", lossy: false)
        assert {:ok, decoded} = Image.open(binary)
        assert Image.has_alpha?(decoded) == Image.has_alpha?(image)
        assert {:ok, +0.0, _difference} = Image.compare(image, decoded)
      end
    end

    test ":quality and :jxl options change the encoding", %{photo: photo} do
      {:ok, low} = Image.write(photo, :memory, suffix: ".jxl", quality: 30)
      {:ok, high} = Image.write(photo, :memory, suffix: ".jxl", quality: 95)
      {:ok, grouped} = Image.write(photo, :memory, suffix: ".jxl", quality: 95, jxl: [quality: 30])

      assert byte_size(low) < byte_size(high)
      assert grouped == low
    end

    test "metadata is kept by default and removed by :strip_metadata", %{photo: photo} do
      {:ok, kept} = Image.write(photo, :memory, suffix: ".jxl")
      {:ok, stripped} = Image.write(photo, :memory, suffix: ".jxl", strip_metadata: true)
      {:ok, minimized} = Image.write(photo, :memory, suffix: ".jxl", minimize_file_size: true)

      assert {:ok, _exif} = Image.exif(Image.open!(kept))
      assert {:error, %Image.Error{reason: :no_exif}} = Image.exif(Image.open!(stripped))
      assert {:error, %Image.Error{reason: :no_exif}} = Image.exif(Image.open!(minimized))
    end
  end

  describe "JPEG 2000 options" do
    test "map to jp2ksave options", %{image: image} do
      assert {:ok, options} =
               Write.validate_options(image, "test.jp2",
                 quality: 90,
                 lossy: false,
                 chroma_subsampling: :on,
                 strip_metadata: true
               )

      assert options[:Q] == 90
      assert options[:lossless] == true
      assert options[:"subsample-mode"] == :VIPS_FOREIGN_SUBSAMPLE_ON
      assert options[:keep] == [:VIPS_FOREIGN_KEEP_NONE]
    end

    test "reject options that JPEG 2000 does not take", %{image: image} do
      for option <- [
            effort: 5,
            compression: :hevc,
            minimize_file_size: true,
            icc_profile: :p3
          ] do
        assert {:error, %Image.Error{reason: :invalid_option}} =
                 Write.validate_options(image, "test.jp2", [option])
      end
    end
  end

  describe "Image.write/3 as JPEG 2000" do
    @describetag :jp2

    setup do
      {:ok, photo: Image.open!(image_path("Kip_small.jpg"))}
    end

    test "writes to a path, memory, a File.Stream and Image.stream!/2", %{photo: photo} do
      Temp.track!()
      dir = Temp.mkdir!()
      path = Path.join(dir, "photo.jp2")
      streamed_path = Path.join(dir, "streamed.jp2")

      assert {:ok, _image} = Image.write(photo, path)
      assert {:ok, memory} = Image.write(photo, :memory, suffix: ".jp2")
      assert {:ok, _image} = Image.write(photo, File.stream!(streamed_path))

      stream =
        photo
        |> Image.stream!(suffix: ".jp2")
        |> Enum.to_list()
        |> IO.iodata_to_binary()

      for binary <- [File.read!(path), memory, File.read!(streamed_path), stream] do
        assert <<0, 0, 0, 0x0C, "jP  ", _rest::binary>> = binary
        assert {:ok, decoded} = Image.open(binary)
        assert Image.shape(decoded) == Image.shape(photo)
      end
    end

    test "a lossless image decodes to the same pixels, alpha included", %{photo: photo} do
      transparent = Image.open!(image_path("penguin_with_alpha.png"))

      for image <- [photo, transparent] do
        assert {:ok, binary} = Image.write(image, :memory, suffix: ".jp2", lossy: false)
        assert {:ok, decoded} = Image.open(binary)
        assert Image.has_alpha?(decoded) == Image.has_alpha?(image)
        assert {:ok, +0.0, _difference} = Image.compare(image, decoded)
      end
    end

    test ":quality, :chroma_subsampling and :jp2 options change the encoding", %{photo: photo} do
      {:ok, low} = Image.write(photo, :memory, suffix: ".jp2", quality: 20)
      {:ok, high} = Image.write(photo, :memory, suffix: ".jp2", quality: 80)
      {:ok, subsampled} = Image.write(photo, :memory, suffix: ".jp2", chroma_subsampling: :on)
      {:ok, default} = Image.write(photo, :memory, suffix: ".jp2")
      {:ok, grouped} = Image.write(photo, :memory, suffix: ".jp2", quality: 80, jp2: [quality: 20])

      assert byte_size(low) < byte_size(high)
      assert byte_size(subsampled) < byte_size(default)
      assert grouped == low
    end
  end

  describe "Image.write/3 as HEIC" do
    @describetag :heic

    setup do
      {:ok, photo: Image.open!(image_path("Kip_small.jpg"))}
    end

    test "writes HEVC to a path, memory, a File.Stream and Image.stream!/2", %{photo: photo} do
      Temp.track!()
      dir = Temp.mkdir!()
      path = Path.join(dir, "photo.heic")
      streamed_path = Path.join(dir, "streamed.heic")

      assert {:ok, _image} = Image.write(photo, path)
      assert {:ok, memory} = Image.write(photo, :memory, suffix: ".heic")
      assert {:ok, _image} = Image.write(photo, File.stream!(streamed_path))

      stream =
        photo
        |> Image.stream!(suffix: ".heic")
        |> Enum.to_list()
        |> IO.iodata_to_binary()

      for binary <- [File.read!(path), memory, File.read!(streamed_path), stream] do
        assert <<_size::bytes-4, "ftypheic", _rest::binary>> = binary
        assert {:ok, decoded} = Image.open(binary)
        assert Image.shape(decoded) == Image.shape(photo)
        assert {:ok, "hevc"} = Vimage.header_value(decoded, "heif-compression")
        assert {:ok, [_red, _green, _blue]} = Image.get_pixel(decoded, 150, 150)
      end
    end

    test "keeps the alpha band" do
      transparent = Image.open!(image_path("penguin_with_alpha.png"))

      assert {:ok, binary} = Image.write(transparent, :memory, suffix: ".heic")
      assert {:ok, decoded} = Image.open(binary)
      assert Image.shape(decoded) == Image.shape(transparent)
    end

    test ":quality and :heif options change the encoding", %{photo: photo} do
      {:ok, low} = Image.write(photo, :memory, suffix: ".heic", quality: 20)
      {:ok, high} = Image.write(photo, :memory, suffix: ".heic", quality: 90)

      {:ok, grouped} =
        Image.write(photo, :memory, suffix: ".heic", quality: 90, heif: [quality: 20])

      assert byte_size(low) < byte_size(high)
      assert grouped == low
    end

    test "metadata is kept by default and removed by :strip_metadata", %{photo: photo} do
      {:ok, kept} = Image.write(photo, :memory, suffix: ".heic")
      {:ok, stripped} = Image.write(photo, :memory, suffix: ".heic", strip_metadata: true)

      assert {:ok, _exif} = Image.exif(Image.open!(kept))
      assert {:error, %Image.Error{reason: :no_exif}} = Image.exif(Image.open!(stripped))
    end

    test ":icc_profile embeds the profile it is given", %{photo: photo} do
      {:ok, srgb} = Image.write(photo, :memory, suffix: ".heic", icc_profile: :srgb)
      {:ok, p3} = Image.write(photo, :memory, suffix: ".heic", icc_profile: :p3)

      assert {:ok, srgb_profile} = Vimage.header_value(Image.open!(srgb), "icc-profile-data")
      assert {:ok, p3_profile} = Vimage.header_value(Image.open!(p3), "icc-profile-data")
      assert srgb_profile != p3_profile
    end
  end
end
