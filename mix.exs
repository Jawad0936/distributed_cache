defmodule DistributedCache.MixProject do
  use Mix.Project

  def project do
    [
      app: :distributed_cache,
      version: "0.1.0",
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      listeners: [Phoenix.CodeReloader],
      deps: deps()
    ]
  end

  def application do
    [
      mod: {DistributedCache.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      # Distributed process registry + supervisor
      {:horde, "~> 0.9"},
      # Automatic BEAM node discovery
      {:libcluster, "~> 3.3"},
      # Phoenix + LiveView
      {:phoenix, "~> 1.7"},
      {:phoenix_live_view, "~> 1.0"},
      {:phoenix_html, "~> 4.0"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      # Telemetry
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      # JSON
      {:jason, "~> 1.4"},
      # HTTP server
      {:plug_cowboy, "~> 2.5"},
      {:bandit, "~> 1.0"}
    ]
  end
end
