defmodule DistributedCacheWeb.Live.DashboardLive do
  @moduledoc """
  Real-time cache statistics dashboard.

  Refreshes every second via `Process.send_after/3` and broadcasts
  updates to all connected browser sessions via PubSub.

  Shows:
  - Hit rate gauge
  - Hits / misses / evictions counters
  - Cache size vs max capacity
  - Per-node stats table (scatter-gather across cluster)
  - Node membership
  """

  use DistributedCacheWeb, :live_view

  alias DistributedCache.Cache.Metrics
  alias DistributedCache.Cache.Store
  alias DistributedCache.Cache.Distributed

  @refresh_ms 1_000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: schedule_refresh()

    {:ok, assign(socket, page_title: "Dashboard", stats: load_stats())}
  end

  @impl true
  def handle_info(:refresh, socket) do
    schedule_refresh()
    {:noreply, assign(socket, stats: load_stats())}
  end

  @impl true
  def handle_event("flush", _params, socket) do
    DistributedCache.flush()
    {:noreply, put_flash(socket, :info, "Cache flushed on all nodes")}
  end

  # ── Render ─────────────────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <style>
      .dashboard { display: grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); gap: 1.25rem; margin-bottom: 1.5rem; }
      .card { background: #1a1d27; border: 1px solid #2d3148; border-radius: 10px; padding: 1.25rem; }
      .card-title { font-size: 0.75rem; font-weight: 600; text-transform: uppercase; letter-spacing: 0.08em; color: #64748b; margin-bottom: 0.5rem; }
      .card-value { font-size: 2rem; font-weight: 700; color: #e2e8f0; }
      .card-sub   { font-size: 0.8rem; color: #64748b; margin-top: 0.25rem; }
      .hit-rate   { color: #34d399; }
      .miss-rate  { color: #f87171; }
      .evictions  { color: #fbbf24; }
      .gauge-bar  { height: 8px; border-radius: 4px; background: #2d3148; margin-top: 0.75rem; overflow: hidden; }
      .gauge-fill { height: 100%; border-radius: 4px; background: linear-gradient(90deg, #6366f1, #818cf8); transition: width 0.4s ease; }
      .node-table { width: 100%; border-collapse: collapse; font-size: 0.85rem; }
      .node-table th { text-align: left; padding: 0.5rem 0.75rem; color: #64748b; border-bottom: 1px solid #2d3148; font-weight: 600; font-size: 0.75rem; text-transform: uppercase; }
      .node-table td { padding: 0.5rem 0.75rem; border-bottom: 1px solid #1e2130; }
      .node-self  { color: #818cf8; }
      .section-title { font-size: 1rem; font-weight: 600; margin-bottom: 1rem; color: #94a3b8; }
      .btn { display: inline-flex; align-items: center; gap: 0.4rem; padding: 0.5rem 1rem; border-radius: 6px; font-size: 0.85rem; font-weight: 600; border: none; cursor: pointer; transition: opacity 0.15s; }
      .btn-danger { background: #7f1d1d; color: #fca5a5; }
      .btn-danger:hover { opacity: 0.8; }
      .capacity-bar { height: 8px; border-radius: 4px; background: #2d3148; margin-top: 0.75rem; overflow: hidden; }
      .capacity-fill { height: 100%; border-radius: 4px; background: linear-gradient(90deg, #0ea5e9, #38bdf8); transition: width 0.4s ease; }
    </style>

    <div style="margin-bottom: 1.5rem; display: flex; align-items: center; justify-content: space-between;">
      <div>
        <h1 style="font-size: 1.4rem; font-weight: 700; color: #e2e8f0;">Cache Dashboard</h1>
        <div style="font-size: 0.8rem; color: #475569; margin-top: 0.2rem;">
          Node: <span style="color: #818cf8;"><%= inspect(node()) %></span>
          &nbsp;·&nbsp; Cluster: <span style="color: #34d399;"><%= length(@stats.cluster_nodes) %> node(s)</span>
        </div>
      </div>
      <button class="btn btn-danger" phx-click="flush" data-confirm="Flush cache on ALL nodes?">
        🗑 Flush All
      </button>
    </div>

    <!-- Top stat cards -->
    <div class="dashboard">
      <div class="card">
        <div class="card-title">Hit Rate</div>
        <div class="card-value hit-rate"><%= @stats.hit_rate %>%</div>
        <div class="gauge-bar"><div class="gauge-fill" style={"width: #{@stats.hit_rate}%"}></div></div>
        <div class="card-sub"><%= @stats.hits %> hits / <%= @stats.misses %> misses</div>
      </div>

      <div class="card">
        <div class="card-title">Cache Size</div>
        <div class="card-value"><%= @stats.size %> <span style="font-size: 1rem; color: #64748b;">/ <%= @stats.max_size %></span></div>
        <div class="capacity-bar"><div class="capacity-fill" style={"width: #{min(@stats.capacity_pct, 100)}%"}></div></div>
        <div class="card-sub"><%= @stats.capacity_pct %>% capacity used</div>
      </div>

      <div class="card">
        <div class="card-title">Total Hits</div>
        <div class="card-value hit-rate"><%= format_num(@stats.hits) %></div>
        <div class="card-sub">cumulative since start</div>
      </div>

      <div class="card">
        <div class="card-title">Total Misses</div>
        <div class="card-value miss-rate"><%= format_num(@stats.misses) %></div>
        <div class="card-sub">cumulative since start</div>
      </div>

      <div class="card">
        <div class="card-title">Evictions (LRU + TTL)</div>
        <div class="card-value evictions"><%= format_num(@stats.evictions) %></div>
        <div class="card-sub"><%= @stats.ttl_expired %> TTL expired</div>
      </div>

      <div class="card">
        <div class="card-title">Cluster Nodes</div>
        <div class="card-value" style="color: #34d399;"><%= length(@stats.cluster_nodes) %></div>
        <div class="card-sub">connected via libcluster</div>
      </div>
    </div>

    <!-- Per-node cluster stats -->
    <div class="card">
      <div class="section-title">Per-Node Statistics</div>
      <table class="node-table">
        <thead>
          <tr>
            <th>Node</th>
            <th>Size</th>
            <th>Hits</th>
            <th>Misses</th>
            <th>Evictions</th>
          </tr>
        </thead>
        <tbody>
          <%= for node_stat <- @stats.cluster_stats do %>
            <tr>
              <td class={if node_stat.node == node(), do: "node-self"}><%= inspect(node_stat.node) %><%= if node_stat.node == node(), do: " (you)" %></td>
              <td><%= node_stat.size %></td>
              <td><%= node_stat.hits %></td>
              <td><%= node_stat.misses %></td>
              <td><%= node_stat.evictions %></td>
            </tr>
          <% end %>
        </tbody>
      </table>
    </div>
    """
  end

  # ── Private ────────────────────────────────────────────────────────────────

  defp load_stats do
    counters   = Metrics.get_counters()
    max_size   = Application.get_env(:distributed_cache, :cache_max_size, 1_000)
    size       = Store.size()
    cap_pct    = if max_size > 0, do: Float.round(size / max_size * 100, 1), else: 0.0
    cluster    = Distributed.cluster_nodes()
    c_stats    = Distributed.cluster_stats()

    %{
      hits:          counters.hits,
      misses:        counters.misses,
      hit_rate:      counters.hit_rate,
      evictions:     counters.evictions,
      ttl_expired:   counters.ttl_expired,
      size:          size,
      max_size:      max_size,
      capacity_pct:  cap_pct,
      cluster_nodes: cluster,
      cluster_stats: c_stats
    }
  end

  defp schedule_refresh do
    Process.send_after(self(), :refresh, @refresh_ms)
  end

  defp format_num(n) when n >= 1_000_000, do: "#{Float.round(n / 1_000_000, 1)}M"
  defp format_num(n) when n >= 1_000, do: "#{Float.round(n / 1_000, 1)}K"
  defp format_num(n), do: to_string(n)
end
