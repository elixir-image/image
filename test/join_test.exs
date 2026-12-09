defmodule Image.Join.Test do
  use ExUnit.Case, async: true
  import Image.TestSupport

  @rainbow_colors [
    violet: [148, 0, 211],
    indigo: [75, 0, 130],
    blue: [0, 0, 255],
    green: [0, 255, 0],
    yellow: [255, 255, 0],
    orange: [255, 127, 0],
    red: [255, 0, 0]
  ]

  @width 64
  @height 64

  def rainbow do
    for color <- Keyword.values(@rainbow_colors) do
      Image.new!(@width, @height, color: color)
    end
  end

  test "Image.join/2" do
    validate_file = "join/rainbow.png"
    validate_path = validate_path(validate_file)

    rainbow = rainbow()
    {:ok, joined} = Image.join(rainbow, across: length(rainbow))

    # {:ok, _image} = Image.write(joined, validate_path)
    assert_images_equal(joined, validate_path)
  end

  test "Image.join/2 fills the shim gaps with the :background color" do
    validate_file = "join/rainbow_green_shim.png"
    validate_path = validate_path(validate_file)

    rainbow = rainbow()
    {:ok, joined} = Image.join(rainbow, across: length(rainbow), shim: 6, background: :green)

    # {:ok, _image} = Image.write(joined, validate_path)
    assert_images_equal(joined, validate_path)
  end

  describe "join!/2" do
    test "joins a list of images" do
      image_1 = Image.new!(5, 5, color: :red)
      image_2 = Image.new!(5, 5, color: :blue)
      assert %Vix.Vips.Image{} = Image.join!([image_1, image_2])
    end

    test "raises on invalid options" do
      image_1 = Image.new!(5, 5, color: :red)
      image_2 = Image.new!(5, 5, color: :blue)

      assert_raise Image.Error, fn ->
        Image.join!([image_1, image_2], across: 0)
      end
    end
  end
end
