defmodule Image.Meme.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  setup do
    Temp.track!()
    dir = Temp.mkdir!()
    {:ok, %{dir: dir}}
  end

  @tag :text

  test "Meme image generation", %{dir: dir} do
    image = image_path("meme.jpg")
    validate_path = validate_path("meme/meme.jpg")

    {:ok, image} = Vimage.new_from_file(image)

    {:ok, meme} =
      Image.meme(image, "One simply cannot", text: "Enjoy image processing without libvips")

    out_path = Temp.path!(suffix: ".jpg", basedir: dir)
    assert :ok = Vimage.write_to_file(meme, out_path)

    assert_images_equal out_path, validate_path
  end

  describe "Image.meme/3" do
    setup do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, %{image: image}}
    end

    test "generates a meme with a headline", %{image: image} do
      assert {:ok, %Vimage{} = meme} = Image.meme(image, "One Does Not Simply")
      assert Image.width(meme) == Image.width(image)
      assert Image.height(meme) == Image.height(image)
    end

    test "generates a meme with options", %{image: image} do
      assert {:ok, %Vimage{}} =
               Image.meme(image, "One Does Not Simply",
                 text: "write tests",
                 transform: :none,
                 color: :yellow,
                 outline_color: :blue,
                 weight: :normal
               )
    end

    test "returns an error for an invalid weight", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.meme(image, "HI", weight: :bogus)
    end

    test "meme!/3 returns an image", %{image: image} do
      assert %Vimage{} = Image.meme!(image, "HI")
    end

    test "meme!/3 raises for an invalid option", %{image: image} do
      assert_raise Image.Error, fn ->
        Image.meme!(image, "HI", weight: :bogus)
      end
    end
  end
end
