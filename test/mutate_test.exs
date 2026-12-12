defmodule Image.MutateTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.MutableImage

  describe "mutate/2" do
    test "returns a mutated image" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, %Vimage{} = mutated} =
               Image.mutate(image, fn mutable ->
                 {:ok, _} = Image.Draw.rect(mutable, 0, 0, 10, 10, color: :black)
               end)

      assert Image.shape(mutated) == {20, 20, 3}
      assert Image.get_pixel!(mutated, 5, 5) == [0, 0, 0]
      assert Image.get_pixel!(mutated, 15, 15) == [255, 255, 255]
    end
  end

  describe "the image given to mutate/2" do
    setup do
      {:ok, image} =
        Vimage.copy_memory(Image.open!("./test/support/images/Kip_small.jpg"))

      {:ok, image: image}
    end

    test "keeps its pixels when it is already in memory", %{image: image} do
      {:ok, pixels} = Vimage.write_to_binary(image)

      assert {:ok, drawn} =
               Image.mutate(image, &Image.Draw.rect(&1, 0, 0, 10, 10, color: :black))

      assert Image.get_pixel!(drawn, 5, 5) == [0, 0, 0]
      refute Image.get_pixel!(image, 5, 5) == [0, 0, 0]
      assert {:ok, ^pixels} = Vimage.write_to_binary(image)
    end

    test "keeps its metadata when it is already in memory", %{image: image} do
      {:ok, orientation} = Vimage.header_value(image, "orientation")

      assert {:ok, rotated} =
               Image.mutate(image, &MutableImage.set(&1, "orientation", :gint, 7))

      assert {:ok, 7} = Vimage.header_value(rotated, "orientation")
      assert {:ok, ^orientation} = Vimage.header_value(image, "orientation")
    end

    test "keeps its pixels and metadata when the callback returns an error", %{image: image} do
      {:ok, pixels} = Vimage.write_to_binary(image)

      assert {:error, %Image.Error{}} =
               Image.mutate(image, fn mutable ->
                 {:ok, _} = Image.Draw.rect(mutable, 0, 0, 10, 10, color: :blue)
                 {:error, :stopped}
               end)

      assert {:ok, ^pixels} = Vimage.write_to_binary(image)
    end

    test "does not change the binary it was made from" do
      binary = :binary.copy(<<255>>, 20 * 20 * 3)
      {:ok, image} = Vimage.new_from_binary(binary, 20, 20, 3, :VIPS_FORMAT_UCHAR)

      assert {:ok, _drawn} =
               Image.mutate(image, &Image.Draw.rect(&1, 0, 0, 10, 10, color: :black))

      assert binary == :binary.copy(<<255>>, 20 * 20 * 3)
    end
  end

  describe "the result of the mutate/2 callback" do
    test "mutate/2 with a callback that returns something unexpected" do
      image = Image.new!(20, 20, color: :red)

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :mutate, value: :nope}} =
               Image.mutate(image, fn _mutable -> :nope end)
    end

    test "mutate/2 returns any {:ok, term} from the callback" do
      image = Image.new!(20, 20, color: :red)

      assert {:ok, {%Vimage{}, 5}} = Image.mutate(image, fn _mutable -> {:ok, 5} end)
    end

    test "mutate/2 with an image that cannot be read into memory returns an error" do
      image = Image.TestSupport.broken_image(fail_on: :truncated)

      assert {:error, %Image.Error{operation: :copy_memory}} =
               Image.mutate(image, fn _mutable -> :ok end)
    end
  end
end
