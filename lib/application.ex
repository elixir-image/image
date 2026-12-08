defmodule Image.Application do
  @moduledoc false

  use Application

  # libvips' untrusted loaders are not blocked here: libvips reads
  # VIPS_BLOCK_UNTRUSTED from the operating-system environment once, when it
  # starts, so setting it from Elixir has no effect. The README describes
  # exporting it or calling `Vix.Vips.block_untrusted_set/1`.
  @doc false
  def start(_type, _args) do
    Supervisor.start_link(
      [],
      strategy: :one_for_one,
      name: Image.Supervisor
    )
  end
end
