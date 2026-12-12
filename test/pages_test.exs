defmodule Image.PagesTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  # 19 pages of 400x287.
  setup do
    {:ok, animation: Image.open!(image_path("animated.gif"), pages: :all)}
  end

  # The number of pages an image has when it is saved, and their size.
  defp saved_pages(image, suffix \\ ".tif") do
    {:ok, binary} = Image.write(image, :memory, suffix: suffix)
    saved = Image.open!(binary, pages: :all)

    case Vimage.header_value(saved, "page-height") do
      {:ok, height} -> {div(Image.height(saved), height), Image.width(saved), height}
      {:error, _reason} -> {1, Image.width(saved), Image.height(saved)}
    end
  end

  describe "extract_pages/1" do
    test "returns the pixels of each page", %{animation: animation} do
      {:ok, pages} = Image.extract_pages(animation)
      assert length(pages) == 19

      for {page, n} <- Enum.with_index(pages), n in [0, 7, 18] do
        {:ok, expected} = Vix.Vips.Operation.extract_area(animation, 0, n * 287, 400, 287)
        assert Vimage.write_to_binary(page) == Vimage.write_to_binary(expected)
      end
    end

    test "returns ordinary images, which do not split when enlarged", %{animation: animation} do
      {:ok, [page | _]} = Image.extract_pages(animation)

      assert Image.pages(page) == 1

      for enlarged <- [Image.resize!(page, 2.0), Image.thumbnail!(page, 800)],
          suffix <- [".gif", ".webp"] do
        assert Image.shape(enlarged) == {800, 574, 4}
        assert saved_pages(enlarged, suffix) == {1, 800, 574}
      end
    end

    test "keeps the other metadata of the image", %{animation: animation} do
      {:ok, [page | _]} = Image.extract_pages(animation)

      assert Vimage.header_value(page, "delay") == Vimage.header_value(animation, "delay")
      assert Image.colorspace(page) == Image.colorspace(animation)
    end

    test "returns the pages that were opened" do
      for options <- [[pages: 5], [page: 3, pages: 5]] do
        image = Image.open!(image_path("animated.gif"), options)
        assert {:ok, [_, _, _, _, _]} = Image.extract_pages(image)
      end
    end

    test "of a page is an error, as of any ordinary image", %{animation: animation} do
      {:ok, [page | _]} = Image.extract_pages(animation)

      assert {:error, %Image.Error{reason: :missing_page_height, operation: :extract_pages}} =
               Image.extract_pages(page)
    end

    test "works on an image opened for sequential access" do
      animation = Image.open!(image_path("animated.gif"), pages: :all, access: :sequential)
      {:ok, pages} = Image.extract_pages(animation)
      assert Enum.map(pages, &elem(saved_pages(&1), 0)) == List.duplicate(1, 19)
    end
  end

  describe "map_join_pages/2" do
    test "gives the function ordinary images", %{animation: animation} do
      {:ok, enlarged} =
        Image.map_join_pages(animation, fn page ->
          assert Image.pages(page) == 1
          Image.resize(page, 2.0)
        end)

      assert Image.pages(enlarged) == 19
      assert saved_pages(enlarged) == {19, 800, 574}
    end

    test "keeps the pages apart when the function rotates them", %{animation: animation} do
      {:ok, rotated} = Image.map_join_pages(animation, &Image.rotate(&1, 90))
      assert saved_pages(rotated) == {19, 287, 400}
    end

    test "joins pages that come out with different heights", %{animation: animation} do
      {:ok, counter} = Agent.start_link(fn -> 0 end)

      {:ok, joined} =
        Image.map_join_pages(animation, fn page ->
          Image.crop(page, 0, 0, 100, 10 + Agent.get_and_update(counter, &{&1, &1 + 1}))
        end)

      assert saved_pages(joined) == {19, 100, 28}
    end

    test "maps the pages that were opened" do
      image = Image.open!(image_path("animated.gif"), pages: 5)
      {:ok, mapped} = Image.map_join_pages(image, &Image.flip(&1, :vertical))

      assert Image.pages(mapped) == 5
      assert saved_pages(mapped) == {5, 400, 287}
    end

    test "names the page the function fails on", %{animation: animation} do
      assert {:error, %Image.Error{reason: :page_failed, operation: :map_join_pages, value: value}} =
               Image.map_join_pages(animation, fn _page -> {:error, :stopped} end)

      assert value == {1, :stopped}
    end
  end

  describe "resize/3 of an animation" do
    test "keeps its pages", %{animation: animation} do
      for {scale, options, size} <- [
            {2.0, [], {800, 574}},
            {0.5, [], {200, 144}},
            {0.3, [], {120, 86}},
            {1.0, [vertical_scale: 2.0], {400, 574}}
          ] do
        {width, height} = size
        resized = Image.resize!(animation, scale, options)

        assert Image.pages(resized) == 19
        assert saved_pages(resized) == {19, width, height}
      end
    end

    test "keeps its pages when saved as GIF and WebP", %{animation: animation} do
      for suffix <- [".gif", ".webp"] do
        assert saved_pages(Image.resize!(animation, 0.25), suffix) == {19, 100, 72}
      end
    end

    test "resizes each page as it would on its own", %{animation: animation} do
      {:ok, pages} = Image.extract_pages(animation)
      {:ok, resized} = Image.extract_pages(Image.resize!(animation, 0.5))

      for {page, resized} <- Enum.zip(pages, resized) do
        assert Image.to_list(resized) == Image.to_list(Image.resize!(page, 0.5))
      end
    end

    test "keeps the delay of each page", %{animation: animation} do
      resized = Image.resize!(animation, 0.5)
      assert Vimage.header_value(resized, "delay") == Vimage.header_value(animation, "delay")
    end

    test "keeps the pages that were opened, and reads them in order" do
      image = Image.open!(image_path("animated.webp"), pages: 4, access: :sequential)
      assert saved_pages(Image.resize!(image, 0.5), ".webp") == {4, 200, 200}
    end
  end

  test "pixelate/2 keeps the pages of an animation", %{animation: animation} do
    assert saved_pages(Image.pixelate!(animation)) == {19, 400, 287}
    assert saved_pages(Image.pixelate!(animation, 1 / 300)) == {19, 400, 287}
  end

  test "crop/5 crops the pages that were opened" do
    image = Image.open!(image_path("animated.gif"), pages: 5)
    cropped = Image.crop!(image, 10, 10, 100, 50)
    assert saved_pages(cropped) == {5, 100, 50}
  end
end
