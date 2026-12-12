defmodule Image.Dhash.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  test "that two images compare equally with dhash" do
    i1_path = image_path("Kamchatka-2019-8754.jpg")
    {:ok, i1} = Image.open(i1_path, access: :random)

    assert {:ok, <<227, 127, 61, 34, 206, 143, 156, 122>>} = Image.dhash(i1)
    assert {:ok, 0} == Image.hamming_distance(i1, i1)
  end

  test "two images produce different dhash" do
    i1_path = image_path("Kamchatka-2019-8754.jpg")
    {:ok, i1} = Image.open(i1_path, access: :random)

    cat_path = image_path("cat.png")
    {:ok, cat} = Image.open(cat_path, access: :random)
    {:ok, i2} = Image.compose!(i1, cat, x: :middle, y: :center) |> Image.flatten()

    assert {:ok, <<227, 127, 61, 34, 206, 143, 156, 122>>} == Image.dhash(i1)
    assert {:ok, <<227, 111, 13, 78, 206, 151, 148, 122>>} == Image.dhash(i2)
    assert {:ok, 10} == Image.hamming_distance(i1, i2)
  end

  describe "Image.dhash/2 and Image.hamming_distance/3" do
    setup do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, %{image: image}}
    end

    test "dhash/1 returns a 64-bit hash by default", %{image: image} do
      assert {:ok, hash} = Image.dhash(image)
      assert bit_size(hash) == 64
    end

    test "dhash/2 supports other hash sizes", %{image: image} do
      assert {:ok, hash} = Image.dhash(image, 16)
      assert bit_size(hash) == 16
    end

    test "dhash/1 is deterministic", %{image: image} do
      assert {:ok, hash_1} = Image.dhash(image)
      assert {:ok, hash_2} = Image.dhash(image)
      assert hash_1 == hash_2
    end

    test "hamming_distance/2 of an image with itself is zero", %{image: image} do
      assert {:ok, 0} = Image.hamming_distance(image, image)
    end

    test "hamming_distance/2 of different images is large", %{image: image} do
      other = Image.open!(image_path("Singapore-2016-09-5887.jpg"))

      assert {:ok, distance} = Image.hamming_distance(image, other)
      assert distance > 20
    end

    test "hamming_distance/3 accepts binary hashes" do
      assert {:ok, 0} = Image.hamming_distance(<<0::64>>, <<0::64>>, 64)

      assert {:ok, 16} =
               Image.hamming_distance(<<0::64>>, <<255, 255, 0, 0, 0, 0, 0, 0>>, 64)
    end

    test "dhash/2 returns a bitstring when the size is not a multiple of 8", %{image: image} do
      assert {:ok, hash} = Image.dhash(image, 36)
      assert bit_size(hash) == 36
      refute is_binary(hash)
    end

    test "hamming_distance/3 of images works for any hash size", %{image: image} do
      other = Image.open!(image_path("Singapore-2016-09-5887.jpg"))

      assert {:ok, 0} = Image.hamming_distance(image, image, 36)
      assert {:ok, distance} = Image.hamming_distance(image, other, 36)
      assert distance in 1..36
    end

    test "hamming_distance/3 accepts bitstring hashes" do
      assert {:ok, 2} = Image.hamming_distance(<<0b1011::4>>, <<0b0001::4>>)
    end

    test "hamming_distance/3 returns an error for hashes of different sizes" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :hamming_distance}} =
               Image.hamming_distance(<<0::64>>, <<0::36>>)
    end

    test "hamming_distance/3 returns an error for an image and a hash", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :hamming_distance}} =
               Image.hamming_distance(image, <<0::64>>)
    end

    test "hamming_distance/3 returns an error for an invalid hash size", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 0}} =
               Image.hamming_distance(image, image, 0)
    end
  end

  describe "an image whose pixels cannot be read" do
    test "dhash/2 returns an error" do
      broken = broken_image()

      assert {:error, %Image.Error{}} = Image.dhash(broken)
    end
  end
end
