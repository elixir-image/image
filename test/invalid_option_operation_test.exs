defmodule Image.InvalidOptionOperationTest do
  use ExUnit.Case, async: true

  # Every function that validates options names itself in the error and
  # reports the offending option as `{key, value}`.

  @corners [{0, 0}, {19, 0}, {19, 19}, {0, 19}]

  @image_functions [
    :affine,
    :apply_tone_curve,
    :avatar,
    :blur,
    :blurhash_encode,
    :chroma_key,
    :chroma_mask,
    :compare,
    :distort,
    :embed,
    :feather,
    :histogram_as_svg,
    :join,
    :linear_gradient,
    :local_contrast,
    :map,
    :meme,
    :modulate,
    :new,
    :open,
    :radial_gradient,
    :resize,
    :ripple,
    :rotate,
    :sharpen,
    :thumbnail,
    :to_polar_coordinates,
    :to_rectangular_coordinates,
    :trim,
    :unsharp_mask,
    :vibrance,
    :vignette,
    :warp_perspective,
    :write
  ]

  setup do
    {:ok, image: Image.new!(20, 20, color: :red)}
  end

  defp call(:affine, image) do
    Image.affine(image, [1, 0, 0, 1], bogus: 1)
  end

  defp call(:apply_tone_curve, image) do
    Image.apply_tone_curve(image, bogus: 1)
  end

  defp call(:avatar, image) do
    Image.avatar(image, bogus: 1)
  end

  defp call(:blur, image) do
    Image.blur(image, bogus: 1)
  end

  defp call(:blurhash_encode, image) do
    Image.Blurhash.encode(image, bogus: 1)
  end

  defp call(:chroma_key, image) do
    Image.chroma_key(image, bogus: 1)
  end

  defp call(:chroma_mask, image) do
    Image.chroma_mask(image, bogus: 1)
  end

  defp call(:compare, image) do
    Image.compare(image, image, bogus: 1)
  end

  defp call(:distort, image) do
    Image.distort(image, [{0, 0}], [{1, 1}], bogus: 1)
  end

  defp call(:embed, image) do
    Image.embed(image, 30, 30, bogus: 1)
  end

  defp call(:feather, image) do
    Image.feather(image, bogus: 1)
  end

  defp call(:histogram_as_svg, image) do
    Image.Histogram.as_svg(image, bogus: 1)
  end

  defp call(:join, image) do
    Image.join([image, image], bogus: 1)
  end

  defp call(:linear_gradient, image) do
    Image.linear_gradient(image, bogus: 1)
  end

  defp call(:local_contrast, image) do
    Image.local_contrast(image, bogus: 1)
  end

  defp call(:map, image) do
    Image.map(image, image, bogus: 1)
  end

  defp call(:meme, _image) do
    Image.meme(Image.new!(200, 200), "Headline", bogus: 1)
  end

  defp call(:modulate, image) do
    Image.modulate(image, bogus: 1)
  end

  defp call(:new, _image) do
    Image.new(10, 10, bogus: 1)
  end

  defp call(:open, _image) do
    Image.open("./test/support/images/Kip_small.jpg", bogus: 1)
  end

  defp call(:radial_gradient, _image) do
    Image.radial_gradient(10, 10, bogus: 1)
  end

  defp call(:resize, image) do
    Image.resize(image, 0.5, bogus: 1)
  end

  defp call(:ripple, image) do
    Image.ripple(image, bogus: 1)
  end

  defp call(:rotate, image) do
    Image.rotate(image, 10, bogus: 1)
  end

  defp call(:sharpen, image) do
    Image.sharpen(image, bogus: 1)
  end

  defp call(:thumbnail, image) do
    Image.thumbnail(image, 10, bogus: 1)
  end

  defp call(:to_polar_coordinates, image) do
    Image.to_polar_coordinates(image, bogus: 1)
  end

  defp call(:to_rectangular_coordinates, image) do
    Image.to_rectangular_coordinates(image, bogus: 1)
  end

  defp call(:trim, image) do
    Image.trim(image, bogus: 1)
  end

  defp call(:unsharp_mask, image) do
    Image.unsharp_mask(image, bogus: 1)
  end

  defp call(:vibrance, image) do
    Image.vibrance(image, 1.0, bogus: 1)
  end

  defp call(:vignette, image) do
    Image.vignette(image, bogus: 1)
  end

  defp call(:warp_perspective, image) do
    Image.warp_perspective(image, @corners, @corners, bogus: 1)
  end

  defp call(:write, image) do
    Image.write(image, Path.join(System.tmp_dir!(), "invalid_option.png"), bogus: 1)
  end

  for name <- @image_functions do
    test "#{name} names itself in an invalid option error", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option} = error} = call(unquote(name), image)
      assert error.operation == unquote(name)
      assert error.value == {:bogus, 1}
    end
  end

  test "each Image.Draw function names itself", %{image: image} do
    assert {:error, %Image.Error{operation: :circle, value: {:bogus, 1}}} =
             Image.Draw.circle(image, 5, 5, 3, bogus: 1)

    assert {:error, %Image.Error{operation: :rect, value: {:bogus, 1}}} =
             Image.Draw.rect(image, 0, 0, 5, 5, bogus: 1)

    assert {:error, %Image.Error{operation: :line, value: {:bogus, 1}}} =
             Image.Draw.line(image, 0, 0, 5, 5, bogus: 1)
  end

  test "each Image.Shape function names itself" do
    assert {:error, %Image.Error{operation: :rect, value: {:bogus, 1}}} =
             Image.Shape.rect(10, 10, bogus: 1)

    assert {:error, %Image.Error{operation: :polygon, value: {:bogus, 1}}} =
             Image.Shape.polygon([{0, 0}, {5, 0}, {5, 5}], bogus: 1)

    assert {:error, %Image.Error{operation: :circle, value: {:bogus, 1}}} =
             Image.Shape.circle(5, bogus: 1)

    assert {:error, %Image.Error{operation: :ellipse, value: {:bogus, 1}}} =
             Image.Shape.ellipse(5, 3, bogus: 1)

    assert {:error, %Image.Error{operation: :line, value: {:bogus, 1}}} =
             Image.Shape.line(0, 0, 5, 5, bogus: 1)
  end

  test "a shape option shared with Image.Text names the shape function" do
    assert {:error, %Image.Error{operation: :circle, value: {:stroke_width, -1}}} =
             Image.Shape.circle(5, stroke_width: -1)
  end

  test "Image.Text names itself with the option and its value" do
    assert {:error, %Image.Error{operation: :text, value: {:bogus, 1}}} =
             Image.Text.text("Hello", bogus: 1)

    assert {:error, %Image.Error{operation: :text, value: {:stroke_width, -1}}} =
             Image.Text.text("Hello", stroke_width: -1)

    assert {:error, %Image.Error{operation: :text, value: {:max_lines, 2}}} =
             Image.Text.text("Hello", max_lines: 2)
  end

  test "mask shape options name rounded and squircle", %{image: image} do
    assert {:error, %Image.Error{operation: :rounded, value: {:radius, -1}}} =
             Image.rounded(image, radius: -1)

    assert {:error, %Image.Error{operation: :squircle, value: {:radius, -1}}} =
             Image.squircle(image, radius: -1)

    assert {:error, %Image.Error{operation: :squircle, value: {:exponent, 0}}} =
             Image.squircle(image, exponent: 0)
  end

  test "drop_shadow names itself", %{image: image} do
    assert {:error, %Image.Error{operation: :drop_shadow, value: {:sigma, 0}}} =
             Image.drop_shadow(image, sigma: 0)

    assert {:error, %Image.Error{operation: :drop_shadow, value: {:opacity, 2.0}}} =
             Image.drop_shadow(image, opacity: 2.0)
  end
end
