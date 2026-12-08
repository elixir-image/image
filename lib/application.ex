defmodule Image.Application do
  @moduledoc false

  # This env var, if set, will prevent `libvips` from loading untrusted
  # loaders. We set it to "TRUE" unless the user has explicitly set
  # something else. See https://github.com/kipcole9/image/issues/9
  @untrusted_env_var "VIPS_BLOCK_UNTRUSTED"

  use Application

  @doc false
  def start(_type, _args) do
    set_safe_loader()
    register_smart_cells()

    Supervisor.start_link(
      [],
      strategy: :one_for_one,
      name: Image.Supervisor
    )
  end

  # Registers the Livebook smart cells when kino is available. `kino` is an
  # optional dependency because it serves only Livebook, so the modules are
  # empty without it and must not be registered. The check is made when
  # this module is compiled, so a consumer without kino gets no warning
  # about an undefined `Kino.SmartCell.register/1`.
  if Code.ensure_loaded?(Kino.SmartCell) do
    defp register_smart_cells do
      Kino.SmartCell.register(Image.SmartCell.Transform)
      :ok
    end
  else
    defp register_smart_cells do
      :ok
    end
  end

  # Sets `VIPS_BLOCK_UNTRUSTED=TRUE` in the environment unless the user
  # has already set it themselves. Prevents libvips from loading
  # untrusted format loaders, which is the secure default.
  defp set_safe_loader do
    unless System.get_env(@untrusted_env_var) do
      System.put_env(@untrusted_env_var, "TRUE")
    end

    :ok
  end
end
