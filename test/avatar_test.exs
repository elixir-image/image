defmodule Image.Avatar.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport
  alias Vix.Vips.Image, as: Vimage

  setup do
    Temp.track!()
    dir = Temp.mkdir!()
    {:ok, %{dir: dir}}
  end

  test "Create avatar", %{dir: dir} do
    image = image_path("Kip_small.jpg")
    {:ok, kip} = Vimage.new_from_file(image)

    {:ok, avatar} = Image.avatar(kip)

    out_path = Temp.path!(suffix: ".png", basedir: dir)
    validate_path = validate_path("Kip_small_avatar.png")

    assert {:ok, _image} = Image.write(avatar, out_path, quality: 50)

    # Image.write!(avatar, validate_path)

    # IO.inspect Image.shape(avatar), label: "Avatar shape"
    # Image.preview avatar
    # Image.preview Image.open!(validate_path)

    assert_images_equal(out_path, validate_path)
  end

  test "Create avatar from small image", %{dir: dir} do
    image = image_path("jose.png")
    {:ok, jose} = Vimage.new_from_file(image)

    {:ok, avatar} = Image.avatar(jose, size: 300)

    out_path = Temp.path!(suffix: ".png", basedir: dir)
    validate_path = validate_path("jose_avatar.png")

    assert {:ok, _image} = Image.write(avatar, out_path, quality: 50)

    # Image.write!(avatar, validate_path)
    #
    # IO.inspect Image.shape(avatar), label: "Avatar shape"
    # Image.preview avatar
    # Image.preview Image.open!(validate_path)

    assert_images_equal(out_path, validate_path)
  end

  test "Squircle avatar", %{dir: dir} do
    image = image_path("Kip_small.jpg")
    {:ok, kip} = Vimage.new_from_file(image)

    {:ok, avatar} = Image.avatar(kip, shape: :squircle)

    out_path = Temp.path!(suffix: ".png", basedir: dir)
    validate_path = validate_path("Kip_small_avatar_squircle.png")

    assert {:ok, _image} = Image.write(avatar, out_path)

    # Image.write!(avatar, validate_path)

    # IO.inspect Image.shape(kip), label: "Image shape"
    # IO.inspect Image.shape(avatar), label: "Avatar shape"
    # Image.preview avatar
    # Image.preview Image.open!(validate_path)

    assert_images_equal(out_path, validate_path)
  end

  @tag :text_avatar
  test "Text-based avatar - circle" do
    validate_path = validate_path("text_avatar.png")

    {:ok, avatar} =
      Image.Text.text!("KC", background_fill_color: :cyan, font_size: 200, padding: 80)
      |> Image.avatar(shape: :circle)

    # IO.inspect Image.shape(avatar), label: "Avatar shape"
    # Image.preview avatar
    # Image.preview Image.open!(validate_path)

    # Image.write!(avatar, validate_path)
    assert_images_equal(avatar, validate_path)
  end

  @tag :text_avatar
  test "Text-based avatar - square" do
    validate_path = validate_path("text_avatar_square.png")

    {:ok, avatar} =
      Image.Text.text!("KC", background_fill_color: :cyan, font_size: 200, padding: 80)
      |> Image.avatar(shape: :square)

    # IO.inspect Image.shape(avatar), label: "Avatar shape"
    # Image.preview avatar
    # Image.preview Image.open!(validate_path)

    # Image.write!(avatar, validate_path)
    assert_images_equal(avatar, validate_path)
  end

  describe "Image.avatar/2 options" do
    test "an unknown option returns an error" do
      assert {:error, %Image.Error{}} =
               Image.avatar(Image.new!(100, 100, color: [10, 20, 30]), bogus: 1)
    end

    test "an invalid size propagates the error" do
      assert {:error, _} = Image.avatar(Image.new!(100, 100, color: [10, 20, 30]), size: -1)
    end
  end

  describe "Image.avatar/2 and avatar!/2 from a file path" do
    test "avatar/2 with an image path" do
      assert {:ok, %Vimage{} = avatar} = Image.avatar(image_path("Kip_small.jpg"))
      assert Image.width(avatar) == Image.Options.Avatar.default_avatar_size()
    end

    test "avatar!/2 returns an image" do
      image = Image.open!(image_path("Kip_small.jpg"))
      assert %Vimage{} = Image.avatar!(image)
    end

    test "avatar!/2 raises for a missing file" do
      assert_raise Image.Error, fn ->
        Image.avatar!("does/not/exist.jpg")
      end
    end
  end
end
