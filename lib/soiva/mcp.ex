defmodule Soiva.MCP do
  @moduledoc """
  Model Context Protocol server for Soiva — lets a Claude agent jam in the
  *same* live session as the human.

  It speaks MCP over stdio (newline-delimited JSON-RPC 2.0), hand-rolled with
  the built-in `JSON` module — no dependencies, same spirit as the OSC and
  ANSI code elsewhere in this repo.

  ## The two-player model

  The human runs the session as a named node and plays in iex/TUI as usual:

      iex --sname soiva --cookie soiva -S mix
      iex> use Soiva
      iex> tempo 120

  Claude Code launches this server as a guest node (see `.mcp.json`). Set
  `SOIVA_NODE` so every tool call is relayed with `:erpc` into the human's
  node — so Claude's `play`/`morph` land on the *human's* Clock and scsynth,
  and the "[soiva] ..." feedback prints in the human's terminal. If the guest
  process dies mid-jam, the session node is untouched and the music plays on.

  Without `SOIVA_NODE` it runs everything in the local node (handy for tests
  and single-node demos).
  """

  @protocol_version "2024-11-05"
  @server_info %{"name" => "soiva", "version" => "0.1.0"}

  # --- entry point ---

  def start(_opts \\ []) do
    connect_to_session()
    log("ready · node=#{inspect(node())} · session=#{inspect(target_node())}")
    loop()
  end

  defp loop do
    case IO.read(:stdio, :line) do
      :eof ->
        :ok

      {:error, _} ->
        :ok

      line ->
        line |> String.trim() |> handle_line()
        loop()
    end
  end

  defp handle_line(""), do: :ok

  defp handle_line(line) do
    case JSON.decode(line) do
      {:ok, msg} -> handle(msg)
      {:error, _} -> log("bad json: #{inspect(line)}")
    end
  end

  # --- JSON-RPC / MCP dispatch ---

  defp handle(%{"method" => "initialize", "id" => id}) do
    reply(id, %{
      "protocolVersion" => @protocol_version,
      "capabilities" => %{"tools" => %{}},
      "serverInfo" => @server_info
    })
  end

  defp handle(%{"method" => "notifications/" <> _}), do: :ok

  defp handle(%{"method" => "ping", "id" => id}), do: reply(id, %{})

  defp handle(%{"method" => "tools/list", "id" => id}) do
    reply(id, %{"tools" => tools()})
  end

  defp handle(%{"method" => "tools/call", "id" => id, "params" => params}) do
    name = params["name"]
    args = params["arguments"] || %{}

    try do
      text = call_tool(name, args)
      reply(id, %{"content" => [%{"type" => "text", "text" => text}]})
    rescue
      e ->
        reply(id, %{
          "content" => [%{"type" => "text", "text" => "error: #{Exception.message(e)}"}],
          "isError" => true
        })
    catch
      :exit, reason ->
        reply(id, %{
          "content" => [%{"type" => "text", "text" => "session unreachable: #{inspect(reason)}"}],
          "isError" => true
        })
    end
  end

  defp handle(%{"id" => id}), do: error(id, -32601, "method not found")
  defp handle(_), do: :ok

  # --- tool catalogue ---

  defp tools do
    [
      tool("get_state", "See what is currently sounding: tempo, swing, root, scale, and every active pattern with its notes. Call this before adding parts so you play *with* the human, not over them.", %{}),
      tool("synths", "List the instruments available to `play` (name, kind, character). Check this so you pick a real synth instead of guessing names.", %{}),
      tool(
        "play",
        "Start or replace a named pattern. pattern is Soiva string notation like \"c2:2 eb2:1 g2:1\" (note:duration, use rest for silence).",
        %{
          "name" => %{"type" => "string", "description" => "pattern name, e.g. kick, bass, lead"},
          "pattern" => %{"type" => "string", "description" => "e.g. \"c1:1 rest:1 c1:1 rest:1\""},
          "synth" => %{"type" => "string", "description" => "synth name, default \"default\""},
          "time" => %{"type" => "string", "description" => "time-shape: linear, reverse, drunk"}
        },
        ["name", "pattern"]
      ),
      tool("stop", "Stop a pattern by name, or \"all\" to stop everything.", %{
        "name" => %{"type" => "string"}
      }, ["name"]),
      tool("tempo", "Set the global tempo in BPM, optionally with swing (0.5 = straight).", %{
        "bpm" => %{"type" => "number"},
        "swing" => %{"type" => "number"}
      }, ["bpm"]),
      tool("morph", "Change a running pattern live: amplitude, time-shape, or notes.", %{
        "name" => %{"type" => "string"},
        "amp" => %{"type" => "number"},
        "time" => %{"type" => "string"},
        "pattern" => %{"type" => "string"}
      }, ["name"]),
      tool("scatter", "Randomly drop notes from a pattern for a looser feel.", %{
        "name" => %{"type" => "string"},
        "prob" => %{"type" => "number", "description" => "drop probability 0..1, default 0.3"}
      }, ["name"]),
      tool(
        "eval_dsl",
        "Escape hatch: run arbitrary Soiva DSL (Soiva.DSL is imported). Use for pattern algebra, chords, curve()/prob() time-shapes — anything the structured tools do not cover.",
        %{"code" => %{"type" => "string", "description" => "e.g. mirror(:lead); morph(:bass, time: curve(:sine, period: 8))"}},
        ["code"]
      )
    ]
  end

  # --- tool handlers (return a human/agent-readable text string) ---

  defp call_tool("get_state", _args) do
    JSON.encode!(dsl(:get_state, []))
  end

  defp call_tool("synths", _args) do
    JSON.encode!(dsl(:synths, []))
  end

  defp call_tool("play", args) do
    opts =
      [pattern: normalize_pattern(args["pattern"])]
      |> put_opt(:synth, args["synth"], &String.to_atom/1)
      |> put_opt(:time, args["time"], &String.to_atom/1)

    dsl(:play, [String.to_atom(args["name"]), opts])
    "playing #{args["name"]}"
  end

  defp call_tool("stop", args) do
    dsl(:stop, [String.to_atom(args["name"])])
    "stopped #{args["name"]}"
  end

  defp call_tool("tempo", args) do
    case args["swing"] do
      nil -> dsl(:tempo, [args["bpm"]])
      swing -> dsl(:tempo, [args["bpm"], [swing: swing]])
    end

    "tempo #{args["bpm"]}"
  end

  defp call_tool("morph", args) do
    changes =
      []
      |> put_opt(:amp, args["amp"])
      |> put_opt(:time, args["time"], &String.to_atom/1)
      |> put_opt(:pattern, args["pattern"], &normalize_pattern/1)

    dsl(:morph, [String.to_atom(args["name"]), changes])
    "morphed #{args["name"]}"
  end

  defp call_tool("scatter", args) do
    dsl(:scatter, [String.to_atom(args["name"]), [prob: args["prob"] || 0.3]])
    "scattered #{args["name"]}"
  end

  defp call_tool("eval_dsl", args) do
    {result, _binding} = eval("import Soiva.DSL\n" <> (args["code"] || ""))
    inspect(result)
  end

  defp call_tool(name, _args), do: "unknown tool: #{name}"

  # --- routing: local node or the human's session node ---

  defp dsl(fun, args) do
    case target_node() do
      :local -> apply(Soiva.DSL, fun, args)
      node -> :erpc.call(node, Soiva.DSL, fun, args)
    end
  end

  defp eval(src) do
    case target_node() do
      :local -> Code.eval_string(src)
      node -> :erpc.call(node, Code, :eval_string, [src])
    end
  end

  defp target_node do
    case System.get_env("SOIVA_NODE") do
      nil -> :local
      "" -> :local
      name -> String.to_atom(name)
    end
  end

  defp connect_to_session do
    case target_node() do
      :local ->
        :ok

      node ->
        ensure_distributed()
        Node.set_cookie(String.to_atom(System.get_env("SOIVA_COOKIE") || "soiva"))

        if Node.connect(node) do
          log("connected to session #{inspect(node)}")
        else
          log("could not reach session #{inspect(node)} — is it started with --sname?")
        end
    end
  end

  defp ensure_distributed do
    unless Node.alive?() do
      # Join the session's network: match its host and short/long naming so
      # distribution actually connects (a 127.0.0.1 node can't reach shortnames).
      host = session_host()
      naming = if String.contains?(host, "."), do: :longnames, else: :shortnames
      :net_kernel.start([String.to_atom("soiva_mcp@" <> host), naming])
    end
  end

  defp session_host do
    case target_node() do
      :local -> "127.0.0.1"
      node -> node |> Atom.to_string() |> String.split("@") |> List.last()
    end
  end

  # --- helpers ---

  defp tool(name, description, properties, required \\ []) do
    %{
      "name" => name,
      "description" => description,
      "inputSchema" => %{
        "type" => "object",
        "properties" => properties,
        "required" => required
      }
    }
  end

  defp normalize_pattern(p) when is_binary(p), do: p
  defp normalize_pattern(p) when is_list(p), do: Enum.join(p, " ")
  defp normalize_pattern(_), do: ""

  defp put_opt(opts, _key, nil), do: opts
  defp put_opt(opts, key, value), do: put_opt(opts, key, value, & &1)

  defp put_opt(opts, _key, nil, _fun), do: opts
  defp put_opt(opts, key, value, fun), do: opts ++ [{key, fun.(value)}]

  defp reply(id, result) do
    emit(%{"jsonrpc" => "2.0", "id" => id, "result" => result})
  end

  defp error(id, code, message) do
    emit(%{"jsonrpc" => "2.0", "id" => id, "error" => %{"code" => code, "message" => message}})
  end

  # stdout is reserved for JSON-RPC frames; one compact JSON object per line.
  defp emit(message), do: IO.puts(:stdio, JSON.encode!(message))

  # stderr is free for logs — MCP clients read it separately from the protocol.
  defp log(message), do: IO.puts(:stderr, "[soiva.mcp] " <> message)
end
