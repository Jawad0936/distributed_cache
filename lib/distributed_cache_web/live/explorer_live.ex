defmodule DistributedCacheWeb.Live.ExplorerLive do
  @moduledoc """
  Browse and manage individual cache keys in real time.

  Features:
  - See all keys currently in the local ETS table
  - Filter by key prefix
  - Manually delete individual keys
  - Insert test keys (useful for demos)
  - Auto-refreshes every 2 seconds
  """

  use DistributedCacheWeb, :live_view

  alias DistributedCache.Cache.Store

  @refresh_ms 2_000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: schedule_refresh()

    {:ok,
     assign(socket,
       page_title: "Key Explorer",
       entries: load_entries(""),
       filter: "",
       insert_key: "",
       insert_value: "",
       insert_ttl: "60"
     )}
  end

  @impl true
  def handle_event("filter", %{"filter" => filter}, socket) do
    {:noreply, assign(socket, filter: filter, entries: load_entries(filter))}
  end

  @impl true
  def handle_event("delete", %{"key" => key}, socket) do
    DistributedCache.delete(key)
    {:noreply,
     socket
     |> put_flash(:info, "Deleted #{key}")
     |> assign(entries: load_entries(socket.assigns.filter))}
  end

  @impl true
  def handle_event("insert", params, socket) do
    key   = params["key"]
    value = params["value"]
    ttl   = String.to_integer(params["ttl"] || "60")

    if key != "" and value != "" do
      DistributedCache.put(key, value, ttl)

      {:noreply,
       socket
       |> put_flash(:info, "Inserted #{key} (TTL #{ttl}s)")
       |> assign(
         entries: load_entries(socket.assigns.filter),
         insert_key: "",
         insert_value: ""
       )}
    else
      {:noreply, put_flash(socket, :error, "Key and value are required")}
    end
  end

  @impl true
  def handle_info(:refresh, socket) do
    schedule_refresh()
    {:noreply, assign(socket, entries: load_entries(socket.assigns.filter))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <style>
      .explorer-header { display: flex; align-items: center; justify-content: space-between; margin-bottom: 1.25rem; }
      .input { background: #1a1d27; border: 1px solid #2d3148; color: #e2e8f0; border-radius: 6px; padding: 0.5rem 0.75rem; font-size: 0.875rem; }
      .input:focus { outline: 2px solid #6366f1; border-color: transparent; }
      .insert-form { background: #1a1d27; border: 1px solid #2d3148; border-radius: 10px; padding: 1.25rem; margin-bottom: 1.5rem; display: flex; gap: 0.75rem; align-items: flex-end; flex-wrap: wrap; }
      .form-group { display: flex; flex-direction: column; gap: 0.3rem; }
      .form-label { font-size: 0.7rem; font-weight: 600; text-transform: uppercase; letter-spacing: 0.06em; color: #64748b; }
      .btn { padding: 0.5rem 1rem; border-radius: 6px; font-size: 0.85rem; font-weight: 600; border: none; cursor: pointer; transition: opacity 0.15s; }
      .btn-primary { background: #6366f1; color: white; }
      .btn-primary:hover { opacity: 0.85; }
      .btn-danger-sm { background: transparent; border: 1px solid #7f1d1d; color: #f87171; padding: 0.25rem 0.6rem; border-radius: 4px; font-size: 0.75rem; cursor: pointer; }
      .btn-danger-sm:hover { background: #7f1d1d; }
      .keys-table { width: 100%; border-collapse: collapse; font-size: 0.85rem; }
      .keys-table th { text-align: left; padding: 0.6rem 0.75rem; color: #64748b; border-bottom: 1px solid #2d3148; font-weight: 600; font-size: 0.75rem; text-transform: uppercase; }
      .keys-table td { padding: 0.6rem 0.75rem; border-bottom: 1px solid #1e2130; font-family: "Fira Code", "Cascadia Code", monospace; }
      .key-cell   { color: #818cf8; }
      .value-cell { color: #94a3b8; max-width: 320px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
      .ttl-cell   { color: #34d399; }
      .expired    { color: #ef4444; }
      .empty-state { text-align: center; padding: 3rem; color: #475569; }
      .count-badge { background: #2d3148; color: #94a3b8; font-size: 0.75rem; padding: 0.2rem 0.6rem; border-radius: 9999px; }
    </style>

    <div class="explorer-header">
      <div>
        <h1 style="font-size: 1.4rem; font-weight: 700; color: #e2e8f0;">Key Explorer</h1>
        <div style="font-size: 0.8rem; color: #475569; margin-top: 0.2rem;">Local node: <span style="color: #818cf8;"><%= inspect(node()) %></span></div>
      </div>
      <span class="count-badge"><%= length(@entries) %> keys</span>
    </div>

    <!-- Insert form -->
    <div class="insert-form">
      <div class="form-group">
        <label class="form-label">Key</label>
        <input class="input" type="text" phx-keyup="insert" phx-value-key="" name="key" value={@insert_key} placeholder="user:123" style="width: 180px;" />
      </div>
      <div class="form-group">
        <label class="form-label">Value</label>
        <input class="input" type="text" name="value" value={@insert_value} placeholder='{"name":"Jojo"}' style="width: 240px;" />
      </div>
      <div class="form-group">
        <label class="form-label">TTL (s)</label>
        <input class="input" type="number" name="ttl" value={@insert_ttl} style="width: 80px;" />
      </div>
      <button class="btn btn-primary" phx-click="insert" phx-value-key={@insert_key} phx-value-value={@insert_value} phx-value-ttl={@insert_ttl}>
        + Insert
      </button>
    </div>

    <!-- Filter -->
    <div style="margin-bottom: 1rem;">
      <input
        class="input"
        type="text"
        placeholder="Filter by key prefix…"
        value={@filter}
        phx-keyup="filter"
        name="filter"
        style="width: 300px;"
      />
    </div>

    <!-- Entries table -->
    <div style="background: #1a1d27; border: 1px solid #2d3148; border-radius: 10px; overflow: hidden;">
      <%= if @entries == [] do %>
        <div class="empty-state">No entries in local cache — insert one above or run <code>DistributedCache.put/3</code> in iex.</div>
      <% else %>
        <table class="keys-table">
          <thead>
            <tr>
              <th>Key</th>
              <th>Value (preview)</th>
              <th>Expires in</th>
              <th>Last accessed</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            <%= for {key, value, expires_at, last_accessed} <- @entries do %>
              <tr>
                <td class="key-cell"><%= key %></td>
                <td class="value-cell"><%= inspect(value) %></td>
                <td class={if ttl_remaining(expires_at) == "expired", do: "expired", else: "ttl-cell"}>
                  <%= ttl_remaining(expires_at) %>
                </td>
                <td style="color: #64748b;"><%= format_ago(last_accessed) %></td>
                <td>
                  <button class="btn-danger-sm" phx-click="delete" phx-value-key={key} data-confirm={"Delete #{key}?"}>
                    Delete
                  </button>
                </td>
              </tr>
            <% end %>
          </tbody>
        </table>
      <% end %>
    </div>
    """
  end

  # ── Private ────────────────────────────────────────────────────────────────

  defp load_entries(filter) do
    Store.all_entries()
    |> Enum.filter(fn {key, _, _, _} ->
      filter == "" or String.starts_with?(to_string(key), filter)
    end)
    |> Enum.sort_by(fn {key, _, _, _} -> key end)
  end

  defp ttl_remaining(nil), do: "∞"
  defp ttl_remaining(expires_at) do
    now = :erlang.monotonic_time(:millisecond)
    remaining_ms = expires_at - now

    cond do
      remaining_ms <= 0      -> "expired"
      remaining_ms < 1_000   -> "<1s"
      remaining_ms < 60_000  -> "#{div(remaining_ms, 1_000)}s"
      true                   -> "#{div(remaining_ms, 60_000)}m #{rem(div(remaining_ms, 1_000), 60)}s"
    end
  end

  defp format_ago(last_accessed) do
    now = :erlang.monotonic_time(:millisecond)
    ago_ms = now - last_accessed

    cond do
      ago_ms < 1_000   -> "just now"
      ago_ms < 60_000  -> "#{div(ago_ms, 1_000)}s ago"
      true             -> "#{div(ago_ms, 60_000)}m ago"
    end
  end

  defp schedule_refresh, do: Process.send_after(self(), :refresh, @refresh_ms)
end
