defmodule Image.Options.ErrorReasonsTest do
  @moduledoc """
  The option validators return an atom `:reason` with the offending
  input in `:value`, never the message string.

  """
  use ExUnit.Case, async: true
  import Image.TestSupport

  setup do
    %{image: Image.new!(10, 10, color: :red)}
  end

  test "an embed offset that cannot fit", %{image: image} do
    assert {:error, %Image.Error{reason: :invalid_option, operation: :embed, value: {:x, 3}}} =
             Image.embed(image, 5, 5)
  end

  test "an embed offset beyond the canvas", %{image: image} do
    assert {:error, %Image.Error{reason: :canvas_too_small, operation: :embed, value: {:x, _}}} =
             Image.embed(image, 20, 20, x: -45)
  end

  test "a blurhash of an image that is not three bands" do
    image = Image.new!(4, 4, color: [1, 2, 3, 255])

    assert {:error, %Image.Error{reason: :wrong_band_count, operation: :blurhash_encode, value: 4}} =
             Image.Blurhash.encode(image)
  end

  test "the removed :autorotate open option" do
    assert {:error,
            %Image.Error{reason: :invalid_option, operation: :open, value: {:autorotate, true}}} =
             Image.open(image_path("Kamchatka-2019-8754.jpg"), autorotate: true)
  end

  test "text :height without :width" do
    assert {:error, %Image.Error{reason: :invalid_option, operation: :text, value: {:height, 50}}} =
             Image.Text.text("hi", height: 50)
  end

  test "an unknown ICC profile", %{image: image} do
    for option <- [:import_icc_profile, :export_icc_profile] do
      assert {:error,
              %Image.Error{
                reason: :unknown_icc_profile,
                operation: :thumbnail,
                value: "/no/such.icc"
              }} = Image.thumbnail(image, 5, [{option, "/no/such.icc"}])
    end

    assert {:error,
            %Image.Error{reason: :unknown_icc_profile, operation: :write, value: "/no/such.icc"}} =
             Image.write(image, :memory, suffix: ".jpg", icc_profile: "/no/such.icc")
  end

  test "a path with no extension and no :suffix", %{image: image} do
    path = Path.join(System.tmp_dir!(), "image_without_extension")

    assert {:error, %Image.Error{reason: :unknown_image_type, operation: :write}} =
             Image.write(image, path)
  end

  test "an invalid :crop option", %{image: image} do
    assert {:error, %Image.Error{reason: :invalid_option, value: {:crop, :bogus}}} =
             Image.thumbnail(image, 5, crop: :bogus)
  end

  test "a crop region with a non-numeric size", %{image: image} do
    assert {:error,
            %Image.Error{reason: :invalid_argument, operation: :crop, value: {:height, :bogus}}} =
             Image.crop(image, 0, 0, 5, :bogus)
  end

  test "a crop region with a zero size", %{image: image} do
    assert {:error, %Image.Error{reason: :invalid_argument, operation: :crop, value: {0, 10}}} =
             Image.crop(image, 0, 0, 0, 10)
  end
end
