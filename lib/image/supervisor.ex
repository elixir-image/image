defmodule Image.Supervisor do
  @moduledoc """
  The supervisor for the processes Image starts.

  Image starts one process: `Image.TaskSupervisor`, a
  `Task.Supervisor` under which `Image.from_req_stream/2` and
  `Image.from_req_stream_with_response/2` run each HTTP request. Running
  the request in its own supervised process means a request that fails
  inside Req or Finch (a redirect to a malformed location, a pool
  timeout) returns an error instead of exiting the calling process.

  By default the `:image` application starts this supervisor, so a host
  that adds the dependency needs to do nothing more.

  A host that wants to own the supervision instead sets the dependency
  to `runtime: false` in its `mix.exs`, so the `:image` application does
  not start it as well:

      {:image, "~> 1.1", runtime: false}

  and lists this module in its own supervision tree:

      children = [
        Image.Supervisor
      ]

      Supervisor.start_link(children, strategy: :one_for_one)

  Only the `from_req_stream` functions need it. Without it running they
  return `{:error, %Image.Error{reason: :not_started}}`.

  ### Start order

  The `from_req_stream` functions also need the `:req` application
  started before they are called, since Req's connection pool runs in
  it. The default form starts `:req` before `:image`. With
  `runtime: false` Mix starts neither `:image` nor the applications it
  depends on that the host does not, so the host depends on `:req`
  itself or lists it in `:extra_applications`. Without `:req` started a
  request returns `{:error, %Image.Error{reason: :request_failed}}`.

  """

  use Supervisor

  @doc """
  Starts the supervisor and `Image.TaskSupervisor` under it.

  ### Arguments

  * `options` is a keyword list of options.

  ### Options

  * `:name` is the name the supervisor is registered under. The default
    is `Image.Supervisor`.

  ### Returns

  * `{:ok, pid}`, or

  * `{:error, reason}` as for `Supervisor.start_link/3`.

  """
  @spec start_link(Keyword.t()) :: Supervisor.on_start()
  def start_link(options \\ []) do
    name = Keyword.get(options, :name, __MODULE__)
    Supervisor.start_link(__MODULE__, options, name: name)
  end

  @impl Supervisor
  def init(_options) do
    children = [
      {Task.Supervisor, name: Image.TaskSupervisor}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end
