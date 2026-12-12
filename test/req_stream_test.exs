if Code.ensure_loaded?(Req) do
  defmodule Image.ReqStreamTest do
    use ExUnit.Case, async: true

    import Image.TestSupport

    # The images are served by a local :inets HTTP server, so Req streams
    # them through Finch with `into: :self`, as it does for a consumer:
    # one {ref, event} message per chunk.

    setup do
      directory = Path.dirname(image_path("Kip_small.jpg"))

      {:ok, server} =
        :inets.start(:httpd,
          port: 0,
          bind_address: {127, 0, 0, 1},
          server_name: ~c"image_test",
          server_root: String.to_charlist(directory),
          document_root: String.to_charlist(directory),
          modules: [:mod_get],
          mime_types: [{~c"jpg", ~c"image/jpeg"}]
        )

      on_exit(fn -> :inets.stop(:httpd, server) end)

      port = Keyword.fetch!(:httpd.info(server), :port)
      {:ok, base_url: "http://127.0.0.1:#{port}"}
    end

    test "opens an image streamed by Req", %{base_url: base_url} do
      assert {:ok, %Vix.Vips.Image{} = image} =
               Image.from_req_stream(base_url <> "/Hong-Kong-2015-07-1998.jpg")

      expected = Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      assert Image.shape(image) == Image.shape(expected)
    end

    test "leaves the caller's other messages in its mailbox, in order", %{base_url: base_url} do
      send(self(), :first)
      send(self(), {make_ref(), {:data, "not from Req"}})
      send(self(), :last)

      assert {:ok, %Vix.Vips.Image{}} = Image.from_req_stream(base_url <> "/Kip_small.jpg")

      assert {:messages, [:first, {_ref, {:data, "not from Req"}}, :last]} =
               Process.info(self(), :messages)
    end

    test "a non-200 response returns an error and leaves no messages behind", %{
      base_url: base_url
    } do
      request = Req.new(url: base_url <> "/no_such_image.jpg", retry: false)

      assert {:error, %Image.Error{reason: :http_error, value: 404, operation: :from_req_stream}} =
               Image.from_req_stream(request)

      assert {:messages, []} = Process.info(self(), :messages)
    end

    test "from_req_stream_with_response returns the response headers without the body", %{
      base_url: base_url
    } do
      assert {:ok, %Vix.Vips.Image{} = image, %Req.Response{status: 200, body: nil} = response} =
               Image.from_req_stream_with_response(base_url <> "/Kip_small.jpg")

      assert Image.shape(image) == Image.shape(Image.open!(image_path("Kip_small.jpg")))
      assert [_etag] = Req.Response.get_header(response, "etag")
      assert [_last_modified] = Req.Response.get_header(response, "last-modified")
      assert {:messages, []} = Process.info(self(), :messages)
    end

    test "from_req_stream_with_response returns the same errors as from_req_stream", %{
      base_url: base_url
    } do
      request = Req.new(url: base_url <> "/no_such_image.jpg", retry: false)

      assert {:error,
              %Image.Error{
                reason: :http_error,
                value: 404,
                operation: :from_req_stream_with_response
              }} = Image.from_req_stream_with_response(request)
    end

    test "a failed request returns an error" do
      # Nothing listens on port 1. Req reports the refusal as a
      # Req.TransportError, and Req 0.5 as a Finch.TransportError.
      request = Req.new(url: "http://127.0.0.1:1/image.jpg", retry: false)

      assert {:error,
              %Image.Error{
                reason: :request_failed,
                value: %{__exception__: true, reason: :econnrefused},
                operation: :from_req_stream
              }} = Image.from_req_stream(request)
    end

    test "a value that is not an http or https URL returns :invalid_argument" do
      for source <- ["", "not a url", "ftp://example.com/image.jpg", "http://", 123, :atom, nil] do
        assert {:error,
                %Image.Error{reason: :invalid_argument, value: ^source, operation: :from_req_stream}} =
                 Image.from_req_stream(source)

        assert {:error,
                %Image.Error{
                  reason: :invalid_argument,
                  operation: :from_req_stream_with_response
                }} = Image.from_req_stream_with_response(source)
      end
    end

    test "a URL Finch cannot connect to returns :invalid_argument and the caller survives" do
      sources = [
        "http://exa mple.com/image.jpg",
        "http://a b/",
        "http://127.0.0.1:70000/image.jpg",
        "http://é.com/image.jpg",
        "http://127.0.0.1:1/image\n.jpg",
        URI.parse("http://a b/"),
        URI.parse("http://127.0.0.1:70000/image.jpg"),
        %URI{scheme: "http", host: "127.0.0.1", port: 99_999, path: "/image.jpg"}
      ]

      for source <- sources do
        assert {:error,
                %Image.Error{reason: :invalid_argument, value: ^source, operation: :from_req_stream}} =
                 Image.from_req_stream(source)
      end
    end

    test "a Req.Request whose URL Req cannot request returns :invalid_argument" do
      requests = [
        Req.new(url: "ftp://example.com/image.jpg"),
        Req.new(url: "http://a b/"),
        Req.new(url: "http://127.0.0.1:70000/image.jpg"),
        Req.new(url: "/image.jpg"),
        Req.new(base_url: "http://a b", url: "/image.jpg"),
        Req.new(base_url: 7, url: "/image.jpg"),
        Req.new()
      ]

      for request <- requests do
        assert {:error,
                %Image.Error{
                  reason: :invalid_argument,
                  value: ^request,
                  operation: :from_req_stream
                }} =
                 Image.from_req_stream(request)
      end
    end

    test "a Req.Request with a base URL streams the image", %{base_url: base_url} do
      request = Req.new(base_url: base_url, url: "/Kip_small.jpg")
      assert {:ok, %Vix.Vips.Image{}} = Image.from_req_stream(request)

      request = Req.new(base_url: fn -> URI.parse(base_url) end, url: "Kip_small.jpg")
      assert {:ok, %Vix.Vips.Image{}} = Image.from_req_stream(request)
    end

    test "a :timeout that is not a non-negative integer returns :invalid_option" do
      for timeout <- [:x, -1, 1.5, "1"] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:timeout, ^timeout}}} =
                 Image.from_req_stream("http://127.0.0.1:1/image.jpg", timeout: timeout)
      end
    end
  end
end
