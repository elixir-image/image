defmodule Image.PreviewTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "Image.preview/1 and Image.p/1" do
    setup do
      original = System.get_env("LC_TERMINAL")
      System.put_env("LC_TERMINAL", "not-an-iterm")

      on_exit(fn ->
        if original do
          System.put_env("LC_TERMINAL", original)
        else
          System.delete_env("LC_TERMINAL")
        end
      end)

      {:ok, %{image: Image.new!(2, 2, color: :red)}}
    end

    test "preview/1 returns an error on an unsupported terminal", %{image: image} do
      assert {:error, %Image.Error{reason: :unsupported_terminal, message: message}} =
               Image.preview(image)

      assert message =~ "Unsupported terminal"
    end

    test "preview/1 of an :ok tuple returns the error unwrapped", %{image: image} do
      assert {:error, %Image.Error{reason: :unsupported_terminal}} = Image.preview({:ok, image})
    end

    test "preview/1 returns the image as given, not the resized preview" do
      original_width = System.get_env("IMAGE_PREVIEW_MAX_WIDTH")
      System.put_env("LC_TERMINAL", "iTerm2")
      System.put_env("IMAGE_PREVIEW_MAX_WIDTH", "4")

      on_exit(fn ->
        if original_width do
          System.put_env("IMAGE_PREVIEW_MAX_WIDTH", original_width)
        else
          System.delete_env("IMAGE_PREVIEW_MAX_WIDTH")
        end
      end)

      image = Image.new!(8, 8, color: :red)

      output =
        ExUnit.CaptureIO.capture_io(fn ->
          assert %Vimage{} = previewed = Image.preview(image)
          assert Image.shape(previewed) == {8, 8, 3}

          assert {:ok, %Vimage{} = previewed} = Image.preview({:ok, image})
          assert Image.shape(previewed) == {8, 8, 3}
        end)

      assert output =~ "1337;File="
    end

    test "p/1 delegates to preview/1", %{image: image} do
      assert {:error, %Image.Error{reason: :unsupported_terminal, message: message}} =
               Image.p(image)

      assert message =~ "Unsupported terminal"
    end
  end
end
