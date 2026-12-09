defmodule Image.WriteTest do
  use ExUnit.Case, async: true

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
  end
end
