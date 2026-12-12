defmodule Image.EnhanceTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  describe "enhance/2" do
    test "accepts an image with an alpha band" do
      image = Image.new!(10, 10, color: [200, 50, 50, 128])

      assert {:ok, enhanced} = Image.enhance(image)
      assert Image.shape(enhanced) == {10, 10, 4}
    end

    test "enhances an image that can be read only once" do
      for name <- ["Hong-Kong-2015-07-1998.jpg", "cat.png"] do
        path = image_path(name)
        repeatable = Image.copy_memory!(Image.thumbnail!(path, 300))

        assert {:ok, enhanced} = Image.enhance(Image.thumbnail!(path, 300))
        assert Image.to_list(enhanced) == Image.to_list(Image.enhance!(repeatable))
      end
    end

    # The operations of 30 calls stop the VM when they are all pending.
    test "can be repeated" do
      opaque = Image.new!(64, 64, color: [200, 50, 90])

      for image <- [opaque, Image.rounded!(opaque)] do
        enhanced = Enum.reduce(1..30, image, fn _index, image -> Image.enhance!(image) end)
        assert {:ok, _png} = Image.write(enhanced, :memory, suffix: ".png")
      end
    end
  end
end
