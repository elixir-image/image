if Code.ensure_loaded?(Req) do
  defmodule Image.SupervisorTest do
    # Stops and restarts the application's task supervisor, so it cannot
    # run alongside other tests.
    use ExUnit.Case, async: false

    import Image.TestSupport

    test "from_req_stream returns :not_started without Image.TaskSupervisor" do
      :ok = Supervisor.terminate_child(Image.Supervisor, Image.TaskSupervisor)
      on_exit(fn -> Supervisor.restart_child(Image.Supervisor, Image.TaskSupervisor) end)

      assert {:error, %Image.Error{reason: :not_started, operation: :from_req_stream}} =
               Image.from_req_stream("http://127.0.0.1:1/image.jpg")
    end

    test "a host can own the supervision by listing Image.Supervisor in its own tree" do
      # As with `runtime: false`: the :image application is not running,
      # so nothing but the host's tree starts Image.Supervisor.
      :ok = Application.stop(:image)
      on_exit(fn -> {:ok, _} = Application.ensure_all_started(:image) end)

      assert {:error, %Image.Error{reason: :not_started}} =
               Image.from_req_stream("http://127.0.0.1:1/image.jpg")

      start_supervised!(Image.Supervisor)

      assert {:ok, %Vix.Vips.Image{}} =
               Image.from_req_stream("http://127.0.0.1:#{serve_image_once()}/image.jpg")
    end

    test "start_link/1 takes no options and runs one instance" do
      assert {:error, {:invalid_options, [name: :second]}} =
               Image.Supervisor.start_link(name: :second)

      assert {:error, {:already_started, pid}} = Image.Supervisor.start_link()
      assert pid == Process.whereis(Image.Supervisor)
    end

    defp serve_image_once do
      body = File.read!(image_path("Kip_small.jpg"))
      {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
      {:ok, port} = :inet.port(listen)

      spawn_link(fn ->
        {:ok, socket} = :gen_tcp.accept(listen)
        {:ok, _request} = :gen_tcp.recv(socket, 0, 5000)

        :ok =
          :gen_tcp.send(
            socket,
            "HTTP/1.1 200 OK\r\ncontent-type: image/jpeg\r\n" <>
              "content-length: #{byte_size(body)}\r\n\r\n" <> body
          )

        :gen_tcp.close(socket)
        :gen_tcp.close(listen)
      end)

      port
    end
  end
end
