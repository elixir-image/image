if match?({:module, _module}, Code.ensure_compiled(Plug)) do
  defmodule StreamImage.Test do
    use ExUnit.Case, async: true

    import Plug.Test
    import Image.TestSupport

    setup do
      Temp.track!()
      dir = Temp.mkdir!()
      {:ok, %{dir: dir}}
    end

    test "Filename from a streamed image is nil" do
      assert nil ==
               image_path("Singapore-2016-09-5887.jpg")
               |> File.stream!(2048, [])
               |> Image.open!()
               |> Image.filename()
    end

    test "Stream an image for reading", %{dir: dir} do
      out_path = Temp.path!(suffix: ".jpg", basedir: dir)

      assert {:ok, _image} =
               image_path("Singapore-2016-09-5887.jpg")
               |> File.stream!(2048, [])
               |> Image.open!()
               |> Image.thumbnail!(200)
               |> Image.write(out_path)
    end

    test "Stream an image for writing", %{dir: dir} do
      out_path = Temp.path!(suffix: ".jpg", basedir: dir)
      stream = File.stream!(out_path, 2048, [])

      assert {:ok, _image} =
               image_path("Singapore-2016-09-5887.jpg")
               |> File.stream!(2048, [])
               |> Image.open!()
               |> Image.thumbnail!(200)
               |> Image.write(stream, suffix: ".jpg")
    end

    test "Stream an image for writing with invalid writer options", %{dir: dir} do
      out_path = Temp.path!(suffix: ".jpg", basedir: dir)
      stream = File.stream!(out_path, 2048, [])

      assert {:error, %Image.Error{}} =
               image_path("Singapore-2016-09-5887.jpg")
               |> File.stream!(2048, [])
               |> Image.open!()
               |> Image.thumbnail!(200)
               |> Image.write(stream, suffix: ".invalid")
    end

    test "Stream an image for writing infers the suffix from the path", %{dir: dir} do
      out_path = Temp.path!(suffix: ".jpg", basedir: dir)
      stream = File.stream!(out_path, 2048, [])

      assert {:ok, _image} =
               image_path("Singapore-2016-09-5887.jpg")
               |> File.stream!(2048, [])
               |> Image.open!()
               |> Image.thumbnail!(200)
               |> Image.write(stream)
    end

    test "Stream an image for writing with no suffix and no path extension", %{dir: dir} do
      out_path = Temp.path!(basedir: dir)
      stream = File.stream!(out_path, 2048, [])

      assert {:error, %Image.Error{}} =
               image_path("Singapore-2016-09-5887.jpg")
               |> File.stream!(2048, [])
               |> Image.open!()
               |> Image.thumbnail!(200)
               |> Image.write(stream)
    end

    test "Stream an image into a Plug.Conn" do
      conn =
        :get
        |> conn("/")
        |> Plug.Conn.send_chunked(200)

      assert {:ok, _image} =
               image_path("Singapore-2016-09-5887.jpg")
               |> File.stream!(2048, [])
               |> Image.open!()
               |> Image.thumbnail!(200)
               |> Image.write(conn, suffix: ".jpg")
    end

    test "Image.stream! into a Plug.Conn" do
      conn =
        :get
        |> conn("/")
        |> Plug.Conn.send_chunked(200)

      assert %Plug.Conn{} =
               image_path("Singapore-2016-09-5887.jpg")
               |> File.stream!(2048, [])
               |> Image.open!()
               |> Image.thumbnail!(200)
               |> Image.stream!(suffix: ".jpg")
               |> Enum.reduce_while(conn, fn chunk, conn ->
                 case Plug.Conn.chunk(conn, chunk) do
                   {:ok, conn} ->
                     {:cont, conn}

                   {:error, :closed} ->
                     {:halt, conn}
                 end
               end)
    end

    test "a TIFF, whose saver seeks, streams by every route" do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, expected} = Image.write(image, :memory, suffix: ".tif", compression: :lzw)

      {:ok, stream} = Image.stream(image, suffix: ".TIF", compression: :lzw)
      assert Enum.into(stream, <<>>) == expected

      {:ok, stream} = Image.stream(image, suffix: ".tiff", compression: :lzw, buffer_size: 4096)
      assert Enum.into(stream, <<>>) == expected

      path = Path.join(Temp.mkdir!(), "kip.tif")
      assert {:ok, _image} = Image.write(image, File.stream!(path), compression: :lzw)
      assert File.read!(path) == expected

      conn =
        :get
        |> conn("/")
        |> Plug.Conn.send_chunked(200)

      assert {:ok, conn} = Image.write(image, conn, suffix: ".tif", compression: :lzw)
      assert conn.resp_body == expected
    end

    test "a HEIF the libvips build cannot encode is an error before streaming" do
      image = Image.open!(image_path("Kip_small.jpg"))

      # HEVC is missing from the precompiled libvips; AV1 is there.
      if match?({:error, _reason}, Image.write(image, :memory, suffix: ".heic")) do
        assert {:error, %Image.Error{}} = Image.stream(image, suffix: ".heic")
      end

      {:ok, stream} = Image.stream(image, suffix: ".heic", compression: :av1)
      assert {:ok, %Vix.Vips.Image{}} = Image.from_binary(Enum.into(stream, <<>>))
    end

    test "a stream takes :pages and :page for every format, as a path does" do
      for file <- ["Kip_small.jpg", "cat.png", "animated.gif"],
          options <- [[pages: :all], [pages: 1], [page: 0], [pages: :all, access: :sequential]] do
        path = image_path(file)
        {:ok, expected} = Image.open(path, options)

        assert {:ok, image} = Image.open(File.stream!(path, 2048, []), options)
        assert Image.shape(image) == Image.shape(expected), "#{file} #{inspect(options)}"
        assert Image.pages(image) == Image.pages(expected)
      end
    end

    test "a stream that is not an image, or not iodata, returns an error" do
      assert {:error, %Image.Error{operation: :open}} = Image.open(["not an image"])
      assert {:error, %Image.Error{operation: :open}} = Image.open(Stream.map([1.5], & &1))
    end

    test "Streaming without a :suffix raises" do
      assert_raise Image.Error, ~r"The option :suffix must be provided", fn ->
        image_path("Singapore-2016-09-5887.jpg")
        |> File.stream!(2048, [])
        |> Image.open!()
        |> Image.thumbnail!(200)
        |> Image.stream!()
      end
    end

    test "Image.stream/2 returns the stream, or an error for invalid options" do
      image = Image.new!(8, 8, color: :red)

      assert {:ok, stream} = Image.stream(image, suffix: ".jpg", buffer_size: 16)
      assert <<0xFF, 0xD8, _rest::binary>> = Enum.into(stream, <<>>)

      assert {:error, %Image.Error{reason: :missing_option, value: :suffix, operation: :stream}} =
               Image.stream(image)

      assert {:error, %Image.Error{reason: :invalid_option, operation: :stream}} =
               Image.stream(image, suffix: ".jpg", quality: :high)

      assert {:error, %Image.Error{reason: :unknown_image_type, operation: :stream}} =
               Image.stream(image, suffix: ".nope")
    end

    test "a :suffix that is not an extension string returns :invalid_option with its value" do
      image = Image.new!(8, 8, color: :red)

      for suffix <- [:png, "png", "", 7] do
        assert {:error,
                %Image.Error{reason: :invalid_option, value: {:suffix, ^suffix}, operation: :stream}} =
                 Image.stream(image, suffix: suffix)

        assert {:error, %Image.Error{reason: :invalid_option, value: {:suffix, ^suffix}}} =
                 Image.write(image, :memory, suffix: suffix)
      end
    end

    test "Image.stream!/2 raises a structured error for invalid options" do
      image = Image.new!(8, 8, color: :red)

      for {options, reason} <- [
            {[suffix: ".nope"], :unknown_image_type},
            {[suffix: ".png", buffer_size: -1], :invalid_option}
          ] do
        error = assert_raise Image.Error, fn -> Image.stream!(image, options) end
        assert %Image.Error{reason: ^reason, operation: :stream} = error
      end
    end

    # test "Streaming from a req async response" do
    #   url = "https://files.amoi.no/dog.webp"
    #   assert {:ok, %Vix.Vips.Image{}} = Image.from_req_stream(url)
    # end
  end
end
