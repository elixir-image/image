defmodule Image.BandsTest do
  use ExUnit.Case, async: true

  describe "split_bands/1 and join_bands/1" do
    test "splits an image into single-band images" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      bands = Image.split_bands(image)

      assert length(bands) == 3
      assert Enum.all?(bands, &(Image.bands(&1) == 1))
      assert Image.get_pixel!(Enum.at(bands, 0), 0, 0) == [10]
      assert Image.get_pixel!(Enum.at(bands, 1), 0, 0) == [20]
      assert Image.get_pixel!(Enum.at(bands, 2), 0, 0) == [30]
    end

    test "join_bands/1 is the inverse of split_bands/1" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      assert {:ok, joined} =
               image
               |> Image.split_bands()
               |> Image.join_bands()

      assert Image.bands(joined) == 3
      assert Image.get_pixel!(joined, 5, 5) == [10, 20, 30]
    end

    test "join_bands/1 returns an error for an empty list" do
      assert {:error, %Image.Error{}} = Image.join_bands([])
    end

    test "join_bands!/1 returns an image" do
      image = Image.new!(10, 10, color: [10, 20, 30])

      joined = Image.join_bands!(Image.split_bands(image))
      assert Image.bands(joined) == 3
    end

    test "join_bands!/1 raises for an empty list" do
      # The empty list reaches the call through a comprehension. A literal
      # `[]` is outside the narrowed spec, so the type checker rejects it
      # even though exercising that path is the point of the test.
      for empty_list <- [[]] do
        assert_raise Image.Error, fn ->
          Image.join_bands!(empty_list)
        end
      end
    end
  end

  describe "band_and/1 with something that is not an image" do
    test "returns :invalid_argument" do
      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.band_and(:not_an_image)
    end
  end
end
