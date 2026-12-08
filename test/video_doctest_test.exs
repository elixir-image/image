# `Image.Video` is compiled only when the optional `:xav` dependency is
# available, and `doctest/1` needs the module when this file is compiled,
# so the module is defined only when `Image.Video` exists.
if Code.ensure_loaded?(Image.Video) do
  defmodule Image.VideoDoctest do
    use ExUnit.Case, async: true

    @moduletag :video

    doctest Image.Video
  end
end
