defmodule Soiva.OSCWireTest do
  @moduledoc """
  Integration test for the audio wire path: a `play` must emit a well-formed
  `/s_new` OSC datagram for the chosen synth on scsynth's UDP port. This covers
  the Clock -> Pattern -> OSC path that unit tests can't reach, by binding a
  listener on 57110 and reading the actual bytes Soiva sends.
  """
  use ExUnit.Case, async: false

  alias Soiva.DSL

  @scsynth_port 57110

  test "play emits a well-formed /s_new for the chosen synth" do
    {:ok, sock} = :gen_udp.open(@scsynth_port, [:binary, active: false, reuseaddr: true])

    try do
      # Fast clock so a step triggers within a few hundred ms.
      DSL.tempo(240)
      DSL.play(:wire_kick, pattern: "c1 c1", synth: :kick)

      deadline = System.monotonic_time(:millisecond) + 3000
      assert {:ok, packet} = recv_s_new(sock, deadline)

      # The address pattern is the null-terminated string at the start.
      assert osc_address(packet) == "/s_new"

      # /s_new carries the synth name plus the params Soiva always sends.
      strings = ascii_strings(packet)
      assert "kick" in strings
      assert "freq" in strings
      assert "amp" in strings
    after
      DSL.stop(:wire_kick)
      :gen_udp.close(sock)
    end
  end

  defp recv_s_new(sock, deadline) do
    timeout = max(0, deadline - System.monotonic_time(:millisecond))

    case :gen_udp.recv(sock, 0, timeout) do
      {:ok, {_ip, _port, data}} ->
        if osc_address(data) == "/s_new", do: {:ok, data}, else: recv_s_new(sock, deadline)

      {:error, :timeout} ->
        :timeout
    end
  end

  defp osc_address(packet) do
    [addr | _] = :binary.split(packet, <<0>>)
    addr
  end

  defp ascii_strings(bin) do
    bin
    |> :binary.bin_to_list()
    |> Enum.chunk_by(&(&1 in 32..126))
    |> Enum.filter(fn chunk -> hd(chunk) in 32..126 and length(chunk) >= 2 end)
    |> Enum.map(&List.to_string/1)
  end
end
