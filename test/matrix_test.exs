defmodule Image.MatrixTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "Image.Matrix.image_from_matrix/1" do
    test "builds an image from an integer matrix" do
      assert {:ok, %Vimage{} = image} = Image.Matrix.image_from_matrix([[1, 2], [3, 4]])

      assert Image.width(image) == 2
      assert Image.height(image) == 2
      assert Image.bands(image) == 1
      assert Vimage.format(image) == :VIPS_FORMAT_INT
      assert Image.get_pixel!(image, 0, 0) == [1]
      assert Image.get_pixel!(image, 1, 1) == [4]
    end

    test "builds a float image from a float matrix" do
      assert {:ok, %Vimage{} = image} = Image.Matrix.image_from_matrix([[1.5, 2.5]])

      assert Image.width(image) == 2
      assert Image.height(image) == 1
      assert Vimage.format(image) == :VIPS_FORMAT_FLOAT
      assert Image.get_pixel!(image, 1, 0) == [2.5]
    end

    test "a mixed integer and float matrix is widened to float" do
      assert {:ok, %Vimage{} = image} =
               Image.Matrix.image_from_matrix([[1, 2.5], [3, 4]])

      assert Vimage.format(image) == :VIPS_FORMAT_FLOAT
    end

    test "returns an error for an empty matrix" do
      assert {:error,
              %Image.Error{
                reason: :invalid_matrix,
                message: "Cannot infer the type of an empty matrix"
              }} =
               Image.Matrix.image_from_matrix([])
    end

    test "returns an error for ragged rows" do
      assert {:error, %Image.Error{reason: :invalid_matrix, value: {[2], [1]}, message: message}} =
               Image.Matrix.image_from_matrix([[1, 2], [3]])

      assert message ==
               "Cannot build image because lists have different shapes: " <>
                 "{2} at position 0 and {1} at position 1"
    end

    test "returns an error for a one-dimensional list" do
      assert {:error, %Image.Error{reason: :invalid_matrix, value: [3], message: message}} =
               Image.Matrix.image_from_matrix([1, 2, 3])

      assert message =~ "must be a two-dimensional list"
      assert message =~ "[3]"
    end

    test "returns an error for a three-dimensional list" do
      assert {:error, %Image.Error{reason: :invalid_matrix, value: [2, 2, 2], message: message}} =
               Image.Matrix.image_from_matrix([[[1, 2], [3, 4]], [[5, 6], [7, 8]]])

      assert message =~ "must be a two-dimensional list"
      assert message =~ "[2, 2, 2]"
    end

    test "returns an error for a non-numeric value" do
      assert {:error,
              %Image.Error{reason: :invalid_matrix, value: :a, message: "Invalid matrix value: :a"}} =
               Image.Matrix.image_from_matrix([[:a]])
    end
  end
end
