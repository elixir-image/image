if Code.ensure_loaded?(Req) and Code.ensure_loaded?(Plug.Conn) do
  defmodule Image.ReqStreamTest do
    use ExUnit.Case, async: true

    import Image.TestSupport

    # Req's plug adapter delivers an `into: :self` response through the
    # mailbox exactly as Finch does: one {ref, event} message per chunk.

    setup do
      jpeg = File.read!(image_path("Kip_small.jpg"))
      {:ok, jpeg: jpeg}
    end

    test "opens an image streamed by Req", %{jpeg: jpeg} do
      request = Req.new(plug: chunked(jpeg, 200))

      assert {:ok, %Vix.Vips.Image{} = image} = Image.from_req_stream(request)
      assert Image.width(image) == Image.width(Image.open!(image_path("Kip_small.jpg")))
    end

    test "leaves the caller's other messages in its mailbox, in order", %{jpeg: jpeg} do
      send(self(), :first)
      send(self(), {make_ref(), {:data, "not from Req"}})
      send(self(), :last)

      request = Req.new(plug: chunked(jpeg, 200))

      assert {:ok, %Vix.Vips.Image{}} = Image.from_req_stream(request)

      assert {:messages, [:first, {_ref, {:data, "not from Req"}}, :last]} =
               Process.info(self(), :messages)
    end

    test "a non-200 response returns an error and leaves no messages behind", %{jpeg: jpeg} do
      request = Req.new(plug: chunked(jpeg, 404), retry: false)

      assert {:error, %Image.Error{reason: :http_error, value: 404, operation: :from_req_stream}} =
               Image.from_req_stream(request)

      assert {:messages, []} = Process.info(self(), :messages)
    end

    test "a failed request returns an error" do
      request =
        Req.new(
          plug: fn conn -> Req.Test.transport_error(conn, :econnrefused) end,
          retry: false
        )

      assert {:error,
              %Image.Error{
                reason: :request_failed,
                value: %Req.TransportError{reason: :econnrefused},
                operation: :from_req_stream
              }} = Image.from_req_stream(request)
    end

    defp chunked(body, status) do
      fn conn ->
        conn = Plug.Conn.send_chunked(conn, status)

        for <<chunk::binary-size(1024) <- body>>, reduce: conn do
          conn ->
            {:ok, conn} = Plug.Conn.chunk(conn, chunk)
            conn
        end
        |> send_rest(body)
      end
    end

    defp send_rest(conn, body) do
      rest_size = rem(byte_size(body), 1024)
      rest = binary_part(body, byte_size(body) - rest_size, rest_size)
      {:ok, conn} = Plug.Conn.chunk(conn, rest)
      conn
    end
  end
end
