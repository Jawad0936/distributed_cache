defmodule DistributedCache.Cache.TTLJanitor do
  @moduledoc """
  GenServer that periodically sweeps the ETS table for expired entries.

  TTL is also enforced lazily on every `get/1` call in Store — the janitor
  is the *proactive* cleanup that prevents memory growing unbounded when
  entries are written but never read again.

  Interval is configured via `:janitor_interval` (milliseconds).
  Default: 30_000 ms (30 seconds).
  """

  use GenServer
  require Logger

  alias DistributedCache.Cache.Store
  alias DistributedCache.Cache.Manager

  @name __MODULE__

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: @name)
  end

  # ── GenServer callbacks ────────────────────────────────────────────────────

  @impl true
  def init([]) do
    schedule_sweep()
    Logger.info("[TTLJanitor] Started — sweep interval #{interval()}ms")
    {:ok, %{sweeps: 0, total_expired: 0}}
  end

  @impl true
  def handle_info(:sweep, state) do
    count = Store.sweep_expired()

    if count > 0 do
      Logger.debug("[TTLJanitor] Swept #{count} expired entries")
      Manager.record_expired(count)
      :telemetry.execute([:cache, :ttl_sweep], %{expired: count}, %{})
    end

    schedule_sweep()

    {:noreply, %{state | sweeps: state.sweeps + 1, total_expired: state.total_expired + count}}
  end

  # ── Private ───────────────────────────────────────────────────────────────

  defp schedule_sweep do
    Process.send_after(self(), :sweep, interval())
  end

  defp interval do
    Application.get_env(:distributed_cache, :janitor_interval, 30_000)
  end
end
