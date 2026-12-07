defmodule Carlos.MixProject do
  use Mix.Project

  def project do
    [
      app: :carlos,
      version: "0.1.0",
      elixir: "~> 1.20",
      start_permanent: true,
      deps: deps(),
      aliases: aliases()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger],
      mod: {Carlos.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      # Nostrum refuses to boot without a token, so keep it out of tests.
      {:nostrum, "~> 0.10.4", runtime: Mix.env() != :test},
      {:req, "~> 0.7.5"},
      {:ecto_sqlite3, "~> 0.25.0"}
    ]
  end

  defp aliases do
    [test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"]]
  end
end
