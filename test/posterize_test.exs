defmodule Image.PosterizeTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  describe "posterize/2 and posterize!/2" do
    setup do
      %{
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "with 2 levels produces only 2 distinct values per band", %{hk: image} do
      {:ok, p2} = Image.posterize(image, 2)

      values =
        for x <- 0..(Image.width(image) - 1)//200,
            y <- 0..(Image.height(image) - 1)//200,
            do: Image.get_pixel!(p2, x, y)

      r_values = values |> Enum.map(&hd/1) |> Enum.uniq()
      assert length(r_values) <= 2
    end

    test "with 256 levels is effectively a no-op", %{hk: image} do
      orig = Image.get_pixel!(image, 100, 100)
      {:ok, p} = Image.posterize(image, 256)
      assert Image.get_pixel!(p, 100, 100) == orig
    end

    test "returns an error for out-of-range levels", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 1}} =
               Image.posterize(image, 1)

      assert {:error, %Image.Error{reason: :invalid_argument, value: 257}} =
               Image.posterize(image, 257)
    end

    test "returns an error for levels of the wrong type", %{hk: image} do
      for levels <- [nil, "", :"", :bad, [1], %{}] ++ [2.5] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^levels}} =
                 Image.posterize(image, levels),
               "#{inspect(levels)} was not rejected"
      end
    end

    test "posterize!/2 raises Image.Error, not FunctionClauseError", %{hk: image} do
      assert_raise Image.Error, fn -> Image.posterize!(image, 1) end
    end
  end
end
