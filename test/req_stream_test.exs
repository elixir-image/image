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

    test "opens an image streamed by Req with a :shrink function", %{base_url: base_url} do
      assert {:ok, image} =
               Image.from_req_stream(base_url <> "/Hong-Kong-2015-07-1998.jpg",
                 shrink: fn _header -> 4 end
               )

      expected = Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"), shrink: 2)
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

    test "a Req.Request whose URL Req cannot request returns :request_failed" do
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
        assert {:error, %Image.Error{reason: :request_failed, operation: :from_req_stream}} =
                 Image.from_req_stream(request)

        assert {:messages, []} = Process.info(self(), :messages)
      end
    end

    test "a Req.Request whose steps set or rewrite its URL streams the image", %{
      base_url: base_url
    } do
      step = &%{&1 | url: URI.parse(base_url <> "/Kip_small.jpg")}

      for request <- [Req.new(url: "s3://bucket/image.jpg"), Req.new(url: "/a.jpg"), Req.new()] do
        request = Req.Request.prepend_request_steps(request, rewrite_url: step)
        assert {:ok, %Vix.Vips.Image{}} = Image.from_req_stream(request)
      end
    end

    test ":timeout can be :infinity", %{base_url: base_url} do
      assert {:ok, %Vix.Vips.Image{}} =
               Image.from_req_stream(base_url <> "/Kip_small.jpg", timeout: :infinity)
    end

    test "a Req.Request with a base URL streams the image", %{base_url: base_url} do
      request = Req.new(base_url: base_url, url: "/Kip_small.jpg")
      assert {:ok, %Vix.Vips.Image{}} = Image.from_req_stream(request)

      request = Req.new(base_url: fn -> URI.parse(base_url) end, url: "Kip_small.jpg")
      assert {:ok, %Vix.Vips.Image{}} = Image.from_req_stream(request)
    end

    test "a URL with brackets in its query is requested as Req would" do
      body = File.read!(image_path("Kip_small.jpg"))

      port =
        serve_once(
          "HTTP/1.1 200 OK\r\ncontent-type: image/jpeg\r\n" <>
            "content-length: #{byte_size(body)}\r\n\r\n" <> body
        )

      assert {:ok, %Vix.Vips.Image{}} =
               Image.from_req_stream("http://127.0.0.1:#{port}/image.jpg?x=[1]")
    end

    test "a redirect to a location Req cannot request returns an error and the caller survives" do
      for location <- ["http://bad host/x", "http://exämple.com/x", "ftp://example.com/x"] do
        port =
          serve_once("HTTP/1.1 302 Found\r\nlocation: #{location}\r\ncontent-length: 0\r\n\r\n")

        request = Req.new(url: "http://127.0.0.1:#{port}/image.jpg", retry: false)

        assert {:error, %Image.Error{reason: :request_failed, operation: :from_req_stream}} =
                 Image.from_req_stream(request)

        assert {:messages, []} = Process.info(self(), :messages)
      end
    end

    test "a body cut short returns :request_failed with the transport exception" do
      body = binary_part(File.read!(image_path("Kip_small.jpg")), 0, 2000)

      port =
        serve_once(
          "HTTP/1.1 200 OK\r\ncontent-type: image/jpeg\r\ncontent-length: 100000\r\n\r\n" <>
            body
        )

      request = Req.new(url: "http://127.0.0.1:#{port}/image.jpg", retry: false)

      assert {:error, %Image.Error{reason: :request_failed, value: %{__exception__: true}} = error} =
               Image.from_req_stream(request)

      assert is_atom(error.reason)
      assert {:messages, []} = Process.info(self(), :messages)
    end

    test "options that are not a keyword list, or an unknown option, return an error" do
      for options <- [:nope, %{timeout: 1}, [1, 2]] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^options}} =
                 Image.from_req_stream("http://127.0.0.1:1/image.jpg", options)
      end

      assert {:error, %Image.Error{reason: :invalid_option, value: {:nope, 1}}} =
               Image.from_req_stream("http://127.0.0.1:1/image.jpg", nope: 1)
    end

    test "takes the options of Image.open/2", %{base_url: base_url} do
      url = base_url <> "/animated.gif"

      assert {:ok, first} = Image.from_req_stream(url)
      assert {:ok, all} = Image.from_req_stream(url, pages: :all, timeout: 4000)
      assert Image.pages(all) == 19
      assert Image.height(all) == 19 * Image.height(first)

      assert {:ok, third, %Req.Response{}} = Image.from_req_stream_with_response(url, page: 2)
      expected = Image.open!(image_path("animated.gif"), page: 2)
      assert Image.to_list(third) == Image.to_list(expected)

      gain_map_url = base_url <> "/gain_map.jpg"
      assert {:ok, kept} = Image.from_req_stream(gain_map_url)
      assert Image.GainMap.gain_map?(kept)
      assert {:ok, dropped} = Image.from_req_stream(gain_map_url, gain_map: :drop)
      refute Image.GainMap.gain_map?(dropped)

      assert {:messages, []} = Process.info(self(), :messages)
    end

    test "takes :pages and :page for a JPEG or PNG, which have one page", %{
      base_url: base_url
    } do
      for file <- ["Hong-Kong-2015-07-1998.jpg", "cat.png"],
          options <- [[pages: :all], [page: 0]] do
        expected = Image.open!(image_path(file))

        assert {:ok, image} = Image.from_req_stream(base_url <> "/" <> file, options)
        assert Image.shape(image) == Image.shape(expected)

        assert {:ok, image, %Req.Response{}} =
                 Image.from_req_stream_with_response(base_url <> "/" <> file, options)

        assert Image.shape(image) == Image.shape(expected)
      end
    end

    test "an invalid option of Image.open/2 returns an error without a request" do
      # Nothing listens on port 1, so a request would return :request_failed.
      url = "http://127.0.0.1:1/image.jpg"

      for option <- [fail_on: :never, access: :backwards, pages: 0, gain_map: :burn, shrink: 99] do
        assert {:error,
                %Image.Error{
                  reason: :invalid_option,
                  value: ^option,
                  operation: :from_req_stream
                }} = Image.from_req_stream(url, [option])

        assert {:error,
                %Image.Error{
                  reason: :invalid_option,
                  value: ^option,
                  operation: :from_req_stream_with_response
                }} = Image.from_req_stream_with_response(url, [option])
      end
    end

    test "fail_on: :truncated refuses an image cut short at its source" do
      {:ok, noise} = Vix.Vips.Operation.gaussnoise(400, 300, sigma: 40.0, mean: 128.0)
      {:ok, image} = Vix.Vips.Operation.cast(noise, :VIPS_FORMAT_UCHAR)

      for suffix <- [".jpg", ".png", ".gif"] do
        whole = Image.write!(image, :memory, suffix: suffix)
        cut = binary_part(whole, 0, div(byte_size(whole) * 7, 10))

        # It opens, with part of it missing, unless asked to refuse it.
        assert {:ok, _binary} = stream_and_write(cut, [])

        assert {:error, %Image.Error{}} = stream_and_write(cut, fail_on: :truncated)

        assert {:ok, _binary} = stream_and_write(whole, fail_on: :truncated)
      end
    end

    defp stream_and_write(body, options) do
      port =
        serve_once([
          "HTTP/1.1 200 OK\r\ncontent-length: #{byte_size(body)}\r\nconnection: close\r\n\r\n",
          body
        ])

      with {:ok, image} <- Image.from_req_stream("http://127.0.0.1:#{port}/image", options) do
        Image.write(image, :memory, suffix: ".png")
      end
    end

    test "a :timeout that is not a non-negative integer returns :invalid_option" do
      for timeout <- [:x, -1, 1.5, "1"] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:timeout, ^timeout}}} =
                 Image.from_req_stream("http://127.0.0.1:1/image.jpg", timeout: timeout)
      end
    end

    test "a request Req retries returns Req's result, not :timed_out" do
      port = serve_each("HTTP/1.1 503 Service Unavailable\r\ncontent-length: 0\r\n\r\n")

      request =
        Req.new(
          url: "http://127.0.0.1:#{port}/a.jpg",
          retry_delay: fn _ -> 100 end,
          retry_log_level: false
        )

      assert {:error, %Image.Error{reason: :http_error, value: 503}} =
               Image.from_req_stream(request, timeout: 50)

      request =
        Req.new(
          url: "http://127.0.0.1:1/a.jpg",
          retry_delay: fn _ -> 100 end,
          retry_log_level: false
        )

      assert {:error, %Image.Error{reason: :request_failed, value: %Req.TransportError{}}} =
               Image.from_req_stream(request, timeout: 50)
    end

    test "a body cut short is not retried and returns the transport error" do
      port =
        serve_each(
          "HTTP/1.1 200 OK\r\ncontent-type: image/jpeg\r\ncontent-length: 100000\r\n\r\nshort"
        )

      request =
        Req.new(
          url: "http://127.0.0.1:#{port}/a.jpg",
          retry_delay: fn _ -> 10 end,
          retry_log_level: false
        )

      assert {:error, %Image.Error{reason: :request_failed, value: %{__exception__: true}}} =
               Image.from_req_stream(request)

      refute_received _
    end

    test "a non-200 status is returned without waiting for its body" do
      for status <- [404, 206] do
        port = serve_stalled("HTTP/1.1 #{status} Status\r\ncontent-length: 1000\r\n\r\npart")
        request = Req.new(url: "http://127.0.0.1:#{port}/a.jpg", receive_timeout: 5000)

        assert {:error, %Image.Error{reason: :http_error, value: ^status}} =
                 Image.from_req_stream(request, timeout: 50)

        refute_received _
      end
    end

    test "the :timeout covers the first chunk of the body" do
      port = serve_stalled("HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\n")
      request = Req.new(url: "http://127.0.0.1:#{port}/a.jpg", receive_timeout: 5000)

      assert {:error, %Image.Error{reason: :timed_out}} =
               Image.from_req_stream(request, timeout: 50)

      refute_received _
    end

    test "a 200 response with an empty body returns :http_error" do
      port = serve_once("HTTP/1.1 200 OK\r\ncontent-length: 0\r\n\r\n")

      assert {:error, %Image.Error{reason: :http_error, value: 200}} =
               Image.from_req_stream("http://127.0.0.1:#{port}/a.jpg")
    end

    test "the request stops when the caller is killed partway through the body" do
      port = serve_stalled("HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\npart", self())

      caller =
        spawn(fn -> Image.from_req_stream("http://127.0.0.1:#{port}/a.jpg", timeout: 10_000) end)

      assert_receive :response_sent, 5000
      Process.exit(caller, :kill)
      assert_receive :connection_closed, 5000
    end

    # Serves every connection with the given raw response and leaves it
    # open, reporting when the response is sent and the client hangs up.
    defp serve_stalled(response, observer \\ nil) do
      {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
      {:ok, port} = :inet.port(listen)
      spawn_link(fn -> serve_stalled_loop(listen, response, observer) end)
      port
    end

    defp serve_stalled_loop(listen, response, observer) do
      {:ok, socket} = :gen_tcp.accept(listen)
      {:ok, _request} = :gen_tcp.recv(socket, 0, 5000)
      :ok = :gen_tcp.send(socket, response)

      if observer do
        send(observer, :response_sent)
        {:error, :closed} = :gen_tcp.recv(socket, 0)
        send(observer, :connection_closed)
      end

      serve_stalled_loop(listen, response, observer)
    end

    # Serves every connection with the given raw response.
    defp serve_each(response) do
      {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
      {:ok, port} = :inet.port(listen)
      spawn_link(fn -> serve_each_loop(listen, response) end)
      port
    end

    defp serve_each_loop(listen, response) do
      {:ok, socket} = :gen_tcp.accept(listen)
      {:ok, _request} = :gen_tcp.recv(socket, 0, 5000)
      :ok = :gen_tcp.send(socket, response)
      :gen_tcp.close(socket)
      serve_each_loop(listen, response)
    end

    # Serves one connection with the given raw response, then closes it.
    defp serve_once(response) do
      {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
      {:ok, port} = :inet.port(listen)

      spawn_link(fn ->
        {:ok, socket} = :gen_tcp.accept(listen)
        {:ok, _request} = :gen_tcp.recv(socket, 0, 5000)
        :ok = :gen_tcp.send(socket, response)
        :gen_tcp.close(socket)
        :gen_tcp.close(listen)
      end)

      port
    end
  end
end
