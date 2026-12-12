defmodule Image.MutateTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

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
