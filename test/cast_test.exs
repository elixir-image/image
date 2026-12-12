defmodule Image.CastTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "cast/2 and cast!/2" do
    test "casts to another band format and back" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, wider} = Image.cast(image, {:u, 16})
      assert Image.band_format(wider) == {:u, 16}

      assert {:ok, restored} = Image.cast(wider, {:u, 8})
      assert Image.band_format(restored) == {:u, 8}
      assert Image.get_pixel!(restored, 5, 5) == [10, 20, 30]
    end

    test "returns an error for an unknown band format" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:error, %Image.Error{}} = Image.cast(image, {:u, 3})
    end

    test "cast!/2 returns an image" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert %Vimage{} = Image.cast!(image, {:f, 32})
    end

    test "cast!/2 raises for an unknown band format" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert_raise Image.Error, fn ->
        Image.cast!(image, {:u, 3})
      end
    end
  end
end
