defmodule Mix.Tasks.Mcp do
  @shortdoc "Start the Soiva MCP server (stdio) so a Claude agent can jam"
  @moduledoc """
  Runs the Model Context Protocol server on stdio.

  Meant to be launched by an MCP client (e.g. Claude Code via `.mcp.json`),
  not run by hand. Set `SOIVA_NODE` to relay tool calls into a running,
  named Soiva session so the agent and the human share one Clock:

      SOIVA_NODE=soiva@your-host mix mcp
  """
  use Mix.Task

  @impl true
  def run(_args) do
    Mix.Task.run("app.start")
    Soiva.MCP.start()
  end
end
