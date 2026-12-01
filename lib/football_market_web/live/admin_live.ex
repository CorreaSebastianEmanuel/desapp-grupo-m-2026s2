# Administration LiveViews:
#   * `FootballMarketWeb.AdministrationLive` (`/administration`) — strategies and market operations
#   * `FootballMarketWeb.AuditLogsLive` (`/administration/audit-logs`) — recent HTTP audit events
#   * `FootballMarketWeb.LocalAdminLive` (`/__local/ops`) — local dev operational dashboard

defmodule FootballMarketWeb.AdministrationLive do
  @moduledoc "Administrator UI for valuation strategies and background operations."
  use FootballMarketWeb, :live_view

  import FootballMarketWeb.WorkspaceComponents, only: [shell: 1, metric_name: 1, role_name: 1]

  alias FootballMarket.{Sync, Valuation}
  alias FootballMarket.Valuation.Configurations
  alias FootballMarketWeb.Workspace.Helpers, as: Session

  @operations_refresh_ms 10_000
  @job_labels %{
    "CatalogSync" => "Sincronización del catálogo",
    "StatisticsImport" => "Importación de estadísticas",
    "StatisticsPreload" => "Revisión de estadísticas",
    "QuoteCalculation" => "Cálculo de cotización",
    "QuoteClose" => "Recálculo de cierre",
    "QuoteRecovery" => "Recuperación de cotizaciones",
    "ConditionalOrderEvaluation" => "Evaluación de órdenes",
    "ConditionalOrderRecovery" => "Recuperación de órdenes"
  }
  @job_states %{
    "available" => "En cola",
    "scheduled" => "Programado",
    "executing" => "En ejecución",
    "retryable" => "Pendiente de reintento",
    "suspended" => "Suspendido",
    "completed" => "Completado",
    "cancelled" => "Cancelado",
    "discarded" => "Fallido"
  }

  def mount(_, _, socket) do
    if connected?(socket),
      do: Process.send_after(self(), :refresh_operations, @operations_refresh_ms)

    {:ok,
     socket
     |> assign(notice: nil, operations_notice: nil)
     |> Session.reload_credit_balance()
     |> reload()
     |> load_operations()}
  end

  def handle_info(:refresh_operations, socket) do
    Process.send_after(self(), :refresh_operations, @operations_refresh_ms)
    {:noreply, load_operations(socket)}
  end

  def handle_event("activate", %{"version_id" => id}, socket) do
    notice =
      case Configurations.activate_for(
             Session.domain_actor(socket.assigns.actor),
             id,
             socket.assigns.active_version_id
           ) do
        {:ok, %{version: version}} ->
          case Sync.run_support_job({:quote_close, version.id}) do
            {:ok, %{conflict?: true}} ->
              "Estrategia activa actualizada. El recálculo de cierre ya está en cola; revisá su estado en Operaciones del mercado."

            {:ok, _job} ->
              "Estrategia activa actualizada. Recálculo de cierre encolado; el ranking y las fichas cambiarán al completarse."

            _ ->
              "Estrategia activa actualizada, pero no se pudo encolar el recálculo de cierre. Revisá Operaciones del mercado."
          end

        {:error, :predecessor_conflict} ->
          "Otra sesión cambió la selección. Revisá la estrategia activa e intentá de nuevo."

        _ ->
          "No se pudo activar la estrategia seleccionada."
      end

    {:noreply, socket |> assign(notice: notice) |> reload() |> load_operations()}
  end

  def handle_event("sync_catalog", _params, socket) do
    notice =
      if Sync.football_data_configured?() do
        case Enum.count(Sync.enqueue_all_catalogs(), &match?({:ok, _}, &1)) do
          0 -> "No se pudo encolar la sincronización del catálogo."
          count -> "Sincronización solicitada para #{count} de las cinco ligas."
        end
      else
        "Configurá el proveedor del catálogo para sincronizar las ligas."
      end

    {:noreply, socket |> assign(operations_notice: notice) |> load_operations()}
  end

  def handle_event("recalculate_quotes", _params, socket) do
    notice =
      if Sync.quote_mapping_configured?() and match?({:ok, _}, Configurations.active()) do
        case Sync.run_support_job("quote_close") do
          {:ok, %{conflict?: true}} -> "Ya hay un recálculo de cierre pendiente."
          {:ok, _job} -> "Recálculo de cierre encolado."
          _ -> "No se pudo encolar el recálculo de cierre."
        end
      else
        "Seleccioná una estrategia y configurá la conversión a créditos para recalcular."
      end

    {:noreply, socket |> assign(operations_notice: notice) |> load_operations()}
  end

  def handle_event(_, _, socket),
    do: {:noreply, assign(socket, notice: "Elegí una de las dos estrategias disponibles.")}

  defp reload(socket) do
    case Configurations.inspect_for(Session.domain_actor(socket.assigns.actor)) do
      {:ok, data} ->
        assign(socket,
          versions: data.versions,
          active_version_id: data.active_version_id,
          configurations_unavailable: false
        )

      _ ->
        assign(socket, versions: [], active_version_id: nil, configurations_unavailable: true)
    end
  end

  defp load_operations(socket) do
    assign(socket,
      jobs: Sync.recent_job_statuses(),
      catalog_sync_configured: Sync.football_data_configured?(),
      quote_mapping_configured: Sync.quote_mapping_configured?()
    )
  end

  defp job_label("FootballMarket.Workers." <> name),
    do: Map.get(@job_labels, name, "Otro trabajo")

  defp job_label(_), do: "Otro trabajo"
  defp job_state(state), do: Map.get(@job_states, state, "Desconocido")

  defp title("balanced"), do: "General"
  defp title("position_aware"), do: "Por posición"
  defp description("balanced"), do: "Los mismos criterios para todos los jugadores."

  defp description("position_aware"),
    do: "Un peso diferente para cada métrica según la posición del jugador."

  defp groups(%{strategy_id: "balanced"}), do: [:overall]
  defp groups(_), do: [:goalkeeper, :defender, :midfielder, :forward]
  defp weights(%{strategy_id: "balanced"} = version, :overall), do: version.config.weights
  defp weights(version, group), do: Map.fetch!(version.config.weights, group)
  defp number(nil), do: "Excluida"
  defp number(%Decimal{} = value), do: Decimal.to_string(value, :normal)
  defp number(value), do: to_string(value)

  defp legacy_selection?(versions, id),
    do: not is_nil(id) and Enum.all?(versions, &(&1.id != id))

  def render(assigns) do
    ~H"""
    <.shell
      actor={@actor}
      destination="/administration"
      administrator={true}
      credit_balance={@credit_balance}
      credit_balance_unavailable={@credit_balance_unavailable}
    >
      <section id="administration" aria-labelledby="administration-heading">
        <header class="page-heading">
          <div>
            <p class="eyebrow">ESPACIO DE TRABAJO / ADMINISTRACIÓN</p>
            <h1 id="administration-heading">Estrategias del mercado</h1>
            <p class="section-description">
              Dos formas de valorar el rendimiento. Elegí la que mejor represente tu visión del juego.
            </p>
          </div>
          <span id="configuration-counts" class="strategy-count">2 fórmulas base</span>
        </header>

        <p :if={@notice} id="activation-notice" class="strategy-notice" role="status">{@notice}</p>
        <p
          :if={@configurations_unavailable}
          id="configuration-unavailable"
          class="strategy-notice"
          role="alert"
        >
          No se pudieron preparar las estrategias. Revisá las posiciones del catálogo e intentá de nuevo.
        </p>
        <p
          :if={!@configurations_unavailable and is_nil(@active_version_id)}
          id="no-active-configuration"
          class="strategy-notice"
        >
          Todavía no hay una estrategia activa. Elegí una para preparar primeras cotizaciones y los próximos cierres.
        </p>
        <p
          :if={!@configurations_unavailable and legacy_selection?(@versions, @active_version_id)}
          id="legacy-active-configuration"
          class="strategy-notice"
        >
          Hay una configuración anterior activa. Elegí General o Por posición para preparar primeras cotizaciones y usar una de las dos bases en los próximos cierres.
        </p>

        <div class="strategy-grid">
          <section :for={version <- @versions} id={"strategy-#{version.strategy_id}"}>
            <article
              id={"configuration-#{version.id}"}
              class={["strategy-card", version.id == @active_version_id && "strategy-card-active"]}
            >
              <div class="strategy-card-top">
                <span class="strategy-symbol" aria-hidden="true">
                  <.icon
                    name={
                      if version.strategy_id == "balanced", do: "hero-scale", else: "hero-user-group"
                    }
                    class="strategy-icon"
                  />
                </span>
                <span :if={version.id == @active_version_id} class="active-configuration">
                  <span class="status-dot"></span>Activa
                </span>
                <span :if={version.id != @active_version_id} class="strategy-origin">Predefinida</span>
              </div>
              <h2>{title(version.strategy_id)}</h2>
              <p class="strategy-description">{description(version.strategy_id)}</p>
              <p class="strategy-summary">
                {if version.strategy_id == "balanced",
                  do: "Goles y asistencias, con descuentos por tarjetas.",
                  else: "Goles, asistencias y acciones de ataque, defensa o arco según el rol."}
              </p>
              <div class="strategy-actions">
                <button
                  :if={version.id != @active_version_id}
                  class="primary-button"
                  phx-click="activate"
                  phx-value-version_id={version.id}
                >Usar {title(version.strategy_id)}</button>
                <span :if={version.id == @active_version_id} class="strategy-selected">
                  Seleccionada para primeras cotizaciones y próximos cierres
                </span>
              </div>
              <details class="strategy-rules">
                <summary>Ver cómo calcula</summary>
                <div
                  class="table-scroll"
                  role="region"
                  aria-label={"Reglas de " <> title(version.strategy_id)}
                  tabindex="0"
                >
                  <table>
                    <thead>
                      <tr>
                        <th scope="col">Métrica</th><th scope="col">Referencia semanal</th>
                        <th :for={group <- groups(version)} scope="col">{role_name(group)}</th>
                      </tr>
                    </thead>
                    <tbody>
                      <tr :for={metric <- Valuation.metrics()}>
                        <th scope="row">{metric_name(metric)}</th>
                        <td>{number(Map.get(version.references, metric))}</td>
                        <td :for={group <- groups(version)}>
                          {number(Map.get(weights(version, group), metric))}
                        </td>
                      </tr>
                    </tbody>
                  </table>
                </div>
                <details class="strategy-version">
                  <summary>Información de la versión</summary>
                  <p>
                    Fórmula {version.formula_version} · Guardada {Calendar.strftime(
                      version.created_at,
                      "%d/%m/%Y %H:%M UTC"
                    )}
                  </p>
                  <p>Identificador: <code>{version.id}</code></p>
                </details>
              </details>
            </article>
          </section>
        </div>

        <section
          id="administration-operations"
          class="surface-panel"
          aria-labelledby="operations-heading"
        >
          <h2 id="operations-heading">Operaciones del mercado</h2>
          <div class="administration-operation-actions">
            <button
              type="button"
              class="secondary-button"
              phx-click="sync_catalog"
              phx-disable-with="Encolando…"
              disabled={!@catalog_sync_configured}
            >Sincronizar catálogo</button>
            <button
              type="button"
              class="secondary-button"
              phx-click="recalculate_quotes"
              phx-disable-with="Encolando…"
              disabled={!@quote_mapping_configured || is_nil(@active_version_id)}
            >Ejecutar recálculo de cierre</button>
          </div>
          <p :if={!@catalog_sync_configured} class="section-description">
            Configurá el proveedor del catálogo para sincronizar las cinco ligas.
          </p>
          <p
            :if={!@quote_mapping_configured || is_nil(@active_version_id)}
            class="section-description"
          >
            Para recalcular, seleccioná una estrategia y configurá la conversión a créditos.
          </p>
          <p
            :if={@operations_notice}
            id="administration-operations-notice"
            class="strategy-notice"
            role="status"
          >
            {@operations_notice}
          </p>

          <h3 id="administration-jobs-heading">Trabajos recientes</h3>
          <%= case @jobs do %>
            <% {:ok, []} -> %>
              <p id="administration-jobs-empty">Todavía no hay trabajos registrados.</p>
            <% {:ok, jobs} -> %>
              <div
                class="table-scroll administration-jobs"
                role="region"
                aria-labelledby="administration-jobs-heading"
                tabindex="0"
              >
                <table id="administration-jobs">
                  <thead>
                    <tr>
                      <th scope="col">Trabajo</th><th scope="col">Estado</th><th scope="col">
                        Intentos
                      </th><th scope="col">Encolado (UTC)</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr :for={job <- jobs} id={"operation-job-#{job.id}"}>
                      <th scope="row">{job_label(job.worker)} · #{job.id}</th>
                      <td>{job_state(job.state)}</td>
                      <td>{job.attempt} / {job.max_attempts}</td>
                      <td>{Calendar.strftime(job.inserted_at, "%d/%m/%Y %H:%M:%S")}</td>
                    </tr>
                  </tbody>
                </table>
              </div>
            <% {:error, :unavailable} -> %>
              <p id="administration-jobs-unavailable" role="status">
                El estado de los trabajos no está disponible en este momento.
              </p>
          <% end %>
        </section>
      </section>
    </.shell>
    """
  end
end

defmodule FootballMarketWeb.AuditLogsLive do
  @moduledoc "Signed-in workspace view of recent HTTP audit events."
  use FootballMarketWeb, :live_view

  import FootballMarketWeb.WorkspaceComponents, only: [shell: 1]
  alias FootballMarket.Accounts
  alias FootballMarket.Observability.HTTPAudit
  alias FootballMarketWeb.Workspace.Helpers, as: Session

  @refresh_interval_ms 1_000
  @methods ~w(GET POST PUT PATCH DELETE HEAD OPTIONS)
  @statuses [
    {"2", "2xx · Éxitos"},
    {"3", "3xx · Redirecciones"},
    {"4", "4xx · Errores de cliente"},
    {"5", "5xx · Errores de servidor"}
  ]

  @impl true
  def mount(_, _, socket) do
    if connected?(socket), do: schedule_refresh()

    {:ok,
     socket
     |> Session.reload_credit_balance()
     |> assign(
       entries: HTTPAudit.recent(),
       include_technical: false,
       paused: false,
       filters: %{query: "", method: "", status: ""}
     )}
  end

  @impl true
  def handle_event(
        "filter_logs",
        %{"filters" => %{"query" => query, "method" => method, "status" => status}},
        socket
      )
      when is_binary(query) and is_binary(method) and is_binary(status) do
    filters = %{query: String.slice(query, 0, 200), method: method, status: status}
    {:noreply, assign(socket, :filters, filters)}
  end

  def handle_event("filter_logs", _, socket), do: {:noreply, socket}

  def handle_event("toggle_technical", _, socket),
    do: {:noreply, assign(socket, :include_technical, !socket.assigns.include_technical)}

  def handle_event("toggle_pause", _, %{assigns: %{paused: true}} = socket),
    do: {:noreply, assign(socket, paused: false, entries: HTTPAudit.recent())}

  def handle_event("toggle_pause", _, socket), do: {:noreply, assign(socket, :paused, true)}

  @impl true
  def handle_info(:refresh_audit_logs, socket) do
    schedule_refresh()

    if socket.assigns.paused do
      {:noreply, socket}
    else
      {:noreply, assign(socket, :entries, HTTPAudit.recent())}
    end
  end

  defp schedule_refresh, do: Process.send_after(self(), :refresh_audit_logs, @refresh_interval_ms)

  defp visible_entries(entries, filters, include_technical) do
    query = filters.query |> String.trim() |> String.downcase()

    Enum.filter(entries, fn entry ->
      (include_technical or not technical?(entry)) and
        (filters.method == "" or filters.method == entry.method) and
        (filters.status == "" or filters.status == status_class(entry.status)) and
        matches_query?(entry, query)
    end)
  end

  defp technical?(entry), do: entry.status < 400 and entry.route in ["unmatched", "/metrics"]

  defp matches_query?(_entry, ""), do: true

  defp matches_query?(entry, query) do
    [entry.route, route_label(entry), actor_label(entry), Map.get(entry, :request_id, "")]
    |> Enum.any?(&String.contains?(String.downcase(&1), query))
  end

  defp status_class(status), do: Integer.to_string(div(status, 100))

  defp actor_label(%{actor_id: "anonymous"}), do: "Anónimo"
  defp actor_label(%{actor_id: actor}), do: actor

  defp route_label(%{route: "unmatched", status: status}) when status >= 400, do: "Sin ruta"
  defp route_label(%{route: "unmatched"}), do: "Recurso sin ruta"
  defp route_label(%{route: route}), do: route

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        visible_entries:
          visible_entries(assigns.entries, assigns.filters, assigns.include_technical),
        methods: @methods,
        statuses: @statuses
      )

    ~H"""
    <.shell
      actor={@actor}
      destination="/administration/audit-logs"
      administrator={Accounts.administrator?(Session.domain_actor(@actor))}
      credit_balance={@credit_balance}
      credit_balance_unavailable={@credit_balance_unavailable}
    >
      <section id="audit-logs" aria-labelledby="audit-logs-heading">
        <header class="page-heading">
          <div>
            <h1 id="audit-logs-heading">Auditoría web</h1>
            <p class="section-description">Solicitudes HTTP recientes del servidor.</p>
          </div>
        </header>

        <div class="audit-console">
          <div class="audit-console-bar">
            <div class="audit-console-state">
              <span class={["audit-live-state", @paused && "audit-paused"]}>
                {if @paused, do: "En pausa", else: "En vivo"}
              </span>
              <span>{length(@visible_entries)} de {length(@entries)} solicitudes</span>
            </div>
            <button type="button" phx-click="toggle_pause">
              {if @paused, do: "Reanudar", else: "Pausar"}
            </button>
          </div>

          <form
            id="audit-log-filters"
            class="audit-filters"
            phx-change="filter_logs"
            phx-submit="filter_logs"
          >
            <label class="audit-search">
              <span>Buscar</span>
              <input
                type="search"
                name="filters[query]"
                value={@filters.query}
                placeholder="Ruta, usuario o ID de solicitud"
                maxlength="200"
                phx-debounce="250"
              />
            </label>
            <label>
              <span>Método</span>
              <select name="filters[method]">
                <option value="">Todos</option>
                <option :for={method <- @methods} value={method} selected={@filters.method == method}>
                  {method}
                </option>
              </select>
            </label>
            <label>
              <span>Estado HTTP</span>
              <select name="filters[status]">
                <option value="">Todos</option>
                <option
                  :for={{value, label} <- @statuses}
                  value={value}
                  selected={@filters.status == value}
                >
                  {label}
                </option>
              </select>
            </label>
            <button
              type="button"
              phx-click="toggle_technical"
              aria-pressed={to_string(@include_technical)}
            >
              Incluir tráfico técnico
            </button>
          </form>

          <p :if={@visible_entries == []} class="audit-empty" role="status">
            {if @entries == [],
              do: "Todavía no hay solicitudes registradas.",
              else: "Ninguna solicitud coincide con los filtros."}
          </p>

          <div
            :if={@visible_entries != []}
            class="audit-log-table"
            role="region"
            aria-label="Resultados de auditoría"
            tabindex="0"
          >
            <table id="audit-log-entries">
              <thead>
                <tr>
                  <th scope="col">Fecha y hora (UTC)</th>
                  <th scope="col">Operación</th>
                  <th scope="col">Estado</th>
                  <th scope="col">Duración</th>
                  <th scope="col">Usuario</th>
                  <th scope="col">ID de solicitud</th>
                  <th scope="col">Parámetros permitidos</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={entry <- @visible_entries}>
                  <td>
                    <time datetime={DateTime.to_iso8601(entry.timestamp)}>
                      {Calendar.strftime(entry.timestamp, "%Y-%m-%d %H:%M:%S.%f")}
                    </time>
                  </td>
                  <th scope="row">
                    <code><span class="audit-method">{entry.method}</span> {route_label(entry)}</code>
                    <span :if={entry.event == "http.request.exception"} class="audit-log-detail">
                      Excepción
                    </span>
                  </th>
                  <td>
                    <span class="audit-status" data-status={status_class(entry.status)}>{entry.status}</span>
                  </td>
                  <td class="audit-duration">{entry.duration_ms} ms</td>
                  <td><code>{actor_label(entry)}</code></td>
                  <td><code>{Map.get(entry, :request_id, "—")}</code></td>
                  <td>
                    <span :if={map_size(entry.parameters) == 0}>—</span>
                    <code :if={map_size(entry.parameters) > 0}>{Jason.encode!(entry.parameters)}</code>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </section>
    </.shell>
    """
  end
end

defmodule FootballMarketWeb.BusinessMetricsLive do
  @moduledoc "Administrator read-only view of retained business aggregates."
  use FootballMarketWeb, :live_view

  import FootballMarketWeb.WorkspaceComponents, only: [shell: 1]
  alias FootballMarket.BusinessMetrics
  alias FootballMarketWeb.Workspace.Helpers, as: Session

  @refresh_interval_ms 30_000

  @impl true
  def mount(_, _, socket) do
    socket =
      socket
      |> Session.reload_credit_balance()
      |> assign(metrics: nil, stale: false, unavailable: false)
      |> refresh()

    if connected?(socket), do: schedule_refresh()

    {:ok, socket}
  end

  @impl true
  def handle_info(:refresh_metrics, socket) do
    updated = refresh(socket)
    schedule_refresh()
    {:noreply, updated}
  end

  defp schedule_refresh, do: Process.send_after(self(), :refresh_metrics, @refresh_interval_ms)

  defp refresh(socket) do
    case BusinessMetrics.dashboard_snapshot(Session.domain_actor(socket.assigns.actor)) do
      {:ok, %{as_of: as_of} = metrics} when is_binary(as_of) ->
        assign(socket, metrics: metrics, stale: false, unavailable: false)

      _ ->
        if socket.assigns.metrics do
          assign(socket, stale: true, unavailable: false)
        else
          assign(socket, metrics: nil, stale: false, unavailable: true)
        end
    end
  end

  @request_states [
    {"successful", "Exitosas"},
    {"pending", "Pendientes"},
    {"running", "En curso"},
    {"retrying", "Reintentando"},
    {"no_quote", "Sin cotización"},
    {"validation_failed", "Con datos inválidos"},
    {"unsupported_strategy", "Estrategia no disponible"},
    {"unreproducible", "No reproducibles"},
    {"exhausted", "Agotadas"}
  ]
  @order_states [
    {"pending", "Pendientes"},
    {"executed", "Ejecutadas"},
    {"cancelled", "Canceladas"},
    {"expired", "Vencidas"},
    {"rejected", "Rechazadas"}
  ]
  @job_states [
    {"available", "Disponibles"},
    {"scheduled", "Programados"},
    {"executing", "En ejecución"},
    {"retryable", "Reintentables"},
    {"completed", "Completados"},
    {"discarded", "Descartados"},
    {"cancelled", "Cancelados"},
    {"suspended", "Suspendidos"}
  ]

  defp cutoff(as_of) do
    case DateTime.from_iso8601(as_of) do
      {:ok, timestamp, _offset} -> Calendar.strftime(timestamp, "%d/%m/%Y · %H:%M:%S UTC")
      _ -> as_of
    end
  end

  defp state_rows(counts, labels) do
    for {state, label} <- labels, do: {label, Map.fetch!(counts, state)}
  end

  defp trade_rows(counts, metric) do
    [
      {"Compras", Map.fetch!(counts.purchases, metric)},
      {"Ventas", Map.fetch!(counts.sales, metric)}
    ]
  end

  attr :daily, :list, required: true

  defp daily_dashboard(assigns) do
    ~H"""
    <section id="metrics-daily" aria-labelledby="metrics-daily-heading">
      <header class="business-metrics-daily-header">
        <h2 id="metrics-daily-heading">Evolución diaria</h2>
        <p>Últimos 7 días en UTC. El día de hoy sigue en curso.</p>
      </header>
      <div class="business-metrics-daily-grid">
        <.daily_chart
          id="metrics-daily-trades"
          title="Operaciones completadas"
          daily={@daily}
          series={[purchases: "Compras", sales: "Ventas"]}
        />
        <.daily_chart
          id="metrics-daily-quotes"
          title="Cotizaciones publicadas"
          description="Cotizaciones de rendimiento generadas cada día."
          daily={@daily}
          series={[performance_quotes: "Cotizaciones de rendimiento"]}
        />
        <.daily_chart
          id="metrics-daily-jobs"
          title="Trabajos en segundo plano"
          description="Resultados de ejecución según los registros retenidos."
          daily={@daily}
          series={[completed_jobs: "Completados", discarded_jobs: "Descartados"]}
        />
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :description, :string, default: nil
  attr :daily, :list, required: true
  attr :series, :list, required: true

  defp daily_chart(assigns) do
    maximum =
      for day <- assigns.daily, {key, _label} <- assigns.series, reduce: 1 do
        maximum -> max(maximum, Map.fetch!(day, key))
      end

    assigns = assign(assigns, maximum: maximum, today: List.last(assigns.daily).date)

    ~H"""
    <article id={@id} class="strategy-card" aria-labelledby={@id <> "-heading"}>
      <h3 id={@id <> "-heading"}>{@title}</h3>
      <ul class="business-metrics-daily-legend">
        <li :for={{key, label} <- @series} data-series={key}>{label}</li>
      </ul>
      <ol class="business-metrics-days">
        <li :for={day <- @daily}>
          <time
            datetime={Date.to_iso8601(day.date)}
            class={["business-metrics-day", day.date == @today && "business-metrics-today"]}
          >
            {if day.date == @today, do: "Hoy", else: Calendar.strftime(day.date, "%d/%m")}
          </time>
          <div class="business-metrics-daily-values">
            <div :for={{key, label} <- @series} data-series={key}>
              <span class="sr-only">{label}:</span>
              <span class="business-metrics-daily-value">{Map.fetch!(day, key)}</span>
              <span
                class="business-metrics-daily-fill"
                style={"height: #{Map.fetch!(day, key) / @maximum * 100}%"}
                aria-hidden="true"
              ></span>
            </div>
          </div>
        </li>
      </ol>
      <p :if={@description} class="business-metrics-daily-note">{@description}</p>
    </article>
    """
  end

  attr :metrics, :map, required: true

  defp dashboard(assigns) do
    assigns =
      assign(assigns,
        order_states: @order_states,
        request_states: @request_states,
        job_states: @job_states
      )

    ~H"""
    <% trades = @metrics.portfolio_activity.counts %>
    <dl class="business-metrics-summary">
      <div :for={
        {label, value, icon} <- [
          {"Cotizaciones de rendimiento", @metrics.quotes.counts.performance_quotes,
           "hero-chart-bar"},
          {"Operaciones del portfolio", trades.purchases.count + trades.sales.count,
           "hero-arrows-right-left"},
          {"Ámbitos importados", @metrics.ingestion.counts.accepted_scopes, "hero-globe-alt"},
          {"Registros de rendimiento", @metrics.ingestion.counts.performance_records,
           "hero-circle-stack"}
        ]
      }>
        <dt><.icon name={icon} class="business-metric-icon" />{label}</dt>
        <dd>{value}</dd>
      </div>
    </dl>

    <div class="business-metrics-grid">
      <section class="strategy-card" aria-labelledby="metrics-orders-heading">
        <h2 id="metrics-orders-heading">Órdenes de compra</h2>
        <.bar_chart
          id="metrics-order-states"
          rows={state_rows(@metrics.conditional_orders.counts.by_status, @order_states)}
        />
      </section>

      <section class="strategy-card" aria-labelledby="metrics-trades-heading">
        <h2 id="metrics-trades-heading">Actividad del portfolio</h2>
        <%= if @metrics.portfolio_activity.status == "empty" do %>
          <.empty_chart />
        <% else %>
          <h3>Operaciones</h3>
          <.bar_chart id="metrics-trade-counts" rows={trade_rows(trades, :count)} />
          <h3>Tokens transferidos</h3>
          <.bar_chart id="metrics-trade-tokens" rows={trade_rows(trades, :token_quantity)} />
        <% end %>
      </section>

      <section class="strategy-card" aria-labelledby="metrics-quotes-heading">
        <h2 id="metrics-quotes-heading">Solicitudes de cálculo</h2>
        <.bar_chart
          id="metrics-quote-states"
          rows={state_rows(@metrics.quotes.counts.requests_by_state, @request_states)}
        />
      </section>

      <section class="strategy-card" aria-labelledby="metrics-jobs-heading">
        <h2 id="metrics-jobs-heading">Trabajos en segundo plano</h2>
        <.bar_chart
          id="metrics-job-states"
          rows={state_rows(@metrics.jobs.counts.by_state, @job_states)}
        />
      </section>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :rows, :list, required: true

  defp bar_chart(assigns) do
    assigns = assign(assigns, :maximum, assigns.rows |> Enum.map(&elem(&1, 1)) |> Enum.max())

    ~H"""
    <%= if @maximum > 0 do %>
      <dl id={@id} class="business-metrics-bars">
        <div :for={{label, count} <- @rows}>
          <dt>{label}</dt>
          <dd>
            {count}
            <span class="business-metrics-track" aria-hidden="true">
              <span style={"width: #{count / @maximum * 100}%"}></span>
            </span>
          </dd>
        </div>
      </dl>
    <% else %>
      <.empty_chart />
    <% end %>
    """
  end

  defp empty_chart(assigns) do
    ~H"""
    <p class="business-metrics-empty">Sin actividad registrada</p>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      actor={@actor}
      destination="/administration/business-metrics"
      administrator={true}
      credit_balance={@credit_balance}
      credit_balance_unavailable={@credit_balance_unavailable}
    >
      <section id="business-metrics" aria-labelledby="business-metrics-heading">
        <header class="page-heading">
          <div>
            <p class="eyebrow">ESPACIO DE TRABAJO / ADMINISTRACIÓN</p>
            <h1 id="business-metrics-heading">Métricas del negocio</h1>
          </div>
        </header>
        <p :if={@unavailable} class="strategy-notice" role="alert" id="business-metrics-unavailable">
          Las métricas no están disponibles ahora. Volvé a intentar más tarde.
        </p>
        <p :if={@stale} class="strategy-notice" role="status" id="business-metrics-stale">
          No se pudo actualizar. Se muestran los últimos datos disponibles.
        </p>
        <p :if={@metrics} class="business-metrics-cutoff">
          Datos retenidos localmente, corte:
          <time datetime={@metrics.as_of}>{cutoff(@metrics.as_of)}</time>
        </p>
        <.daily_dashboard :if={@metrics} daily={@metrics.daily} />
        <h2 :if={@metrics} id="metrics-total-heading">Totales registrados</h2>
        <.dashboard :if={@metrics} metrics={@metrics} />
      </section>
    </.shell>
    """
  end
end

defmodule FootballMarketWeb.LocalAdminLive do
  @moduledoc "Development-only local operations LiveView (`/__local/ops`)."
  use FootballMarketWeb, :live_view

  alias FootballMarket.Sync
  alias FootballMarket.Infrastructure.Health

  @refresh_ms 10_000
  @table_labels %{
    users: "Usuarios",
    leagues: "Ligas",
    seasons: "Temporadas",
    teams: "Equipos",
    players: "Jugadores",
    matches: "Partidos",
    performances: "Estadísticas por partido",
    jobs: "Jobs Oban"
  }

  def mount(_params, _session, socket) do
    {:ok, socket |> assign(notice: nil, refresh_timer: nil) |> reload_data()}
  end

  def handle_info({:timeout, timer, :refresh}, %{assigns: %{refresh_timer: timer}} = socket) do
    {:noreply, reload_data(socket)}
  end

  def handle_info({:timeout, _old_timer, :refresh}, socket), do: {:noreply, socket}

  def handle_event("refresh", _params, socket), do: {:noreply, reload_data(socket)}

  def handle_event("start_catalog", _params, socket) do
    queued = Sync.enqueue_all_catalogs() |> Enum.count(&match?({:ok, _}, &1))

    notice =
      if queued == 5,
        do: "Sincronización completa encolada para las cinco ligas.",
        else: "Se encolaron #{queued} de cinco ligas."

    {:noreply, socket |> assign(:notice, notice) |> reload_data()}
  end

  def handle_event("run_support_job", %{"job" => job}, socket) do
    notice =
      case Sync.run_support_job(job) do
        {:ok, _} -> "Job auxiliar encolado para ejecución inmediata."
        _ -> "No se pudo encolar ese job auxiliar."
      end

    {:noreply, socket |> assign(:notice, notice) |> reload_data()}
  end

  def handle_event("run_job", %{"id" => id}, socket) when is_binary(id) or is_integer(id) do
    notice =
      case Sync.retry_job(id) do
        {:ok, job_id} -> "Job #{job_id} listo para ejecutarse."
        _ -> "No se pudo reintentar ese job."
      end

    {:noreply, socket |> assign(:notice, notice) |> reload_data()}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}

  def render(assigns) do
    ~H"""
    <main id="local-admin" class="local-admin">
      <header class="local-admin-header">
        <div>
          <p class="eyebrow">SOLO DESARROLLO LOCAL</p>
          <h1>Operaciones</h1>
          <p>Salud del sistema, catálogo y trabajos en segundo plano.</p>
        </div>
        <button type="button" phx-click="refresh">Actualizar</button>
      </header>

      <p :if={@notice} id="local-admin-notice" role="status">{@notice}</p>

      <section
        id="ops-health"
        class="local-admin-panel ops-health"
        aria-labelledby="ops-health-heading"
      >
        <header class="ops-health-header">
          <h2 id="ops-health-heading">Salud del sistema</h2>
          <div class="ops-health-update">
            <span class="ops-health-connection" role="status">
              <span class="ops-health-live">
                <span class="ops-health-signal" aria-hidden="true"><i></i><i></i><i></i></span>
                En vivo
              </span>
              <span class="ops-health-offline">Conectando…</span>
            </span>
            <span id="ops-health-checked">
              Última comprobación
              <time datetime={DateTime.to_iso8601(@health_checked_at)}>
                {Calendar.strftime(@health_checked_at, "%H:%M:%S")} UTC
              </time>
            </span>
          </div>
        </header>

        <dl class="ops-health-grid">
          <div>
            <dt><a href="/health/live">Aplicación</a></dt>
            <dd class="status-good">En ejecución</dd>
          </div>
          <div>
            <dt><a href="/health/ready">Disponibilidad</a></dt>
            <dd class={status_class(@readiness.status)}>{status_label(@readiness.status)}</dd>
          </div>
          <div :for={{service, name} <- [postgresql: "PostgreSQL", redis: "Redis", oban: "Oban"]}>
            <dt>{name}</dt>
            <dd class={status_class(@readiness.dependencies[service])}>
              {status_label(@readiness.dependencies[service])}
            </dd>
          </div>
        </dl>
        <p :if={@readiness.dependencies.redis == :degraded} class="ops-health-note">
          Redis está fuera de servicio. El ranking puede seguir leyendo desde PostgreSQL.
        </p>
        <div class="ops-health-details">
          <p>
            <a href="/health/info">{@health_info.application} {@health_info.version}</a>
            <span>Elixir {@health_info.elixir} · OTP {@health_info.otp_release}</span>
          </p>
          <a
            class="ops-health-dashboard"
            href="http://localhost:3000/d/football-market/football-market"
            target="_blank"
            rel="noopener"
          >
            Ver tablero de Grafana <.icon name="hero-arrow-top-right-on-square" />
          </a>
        </div>
      </section>

      <section class="local-admin-panel">
        <h2>Datos</h2>
        <p :if={@db.name}>Base de datos <strong>{@db.name}</strong></p>
        <dl class="local-admin-counts">
          <div :for={{label, value} <- @table_counts}>
            <dt>{label}</dt><dd>{value}</dd>
          </div>
        </dl>
      </section>

      <section class="local-admin-panel">
        <h2>Jobs</h2>
        <div class="local-admin-job-grid">
          <button :if={@football_data_configured} type="button" phx-click="start_catalog">
            Sincronizar catálogo completo
          </button>
          <button type="button" phx-click="run_support_job" phx-value-job="quote_close">
            Cierre de cotizaciones
          </button>
          <button type="button" phx-click="run_support_job" phx-value-job="quote_recovery">
            Recuperar cotizaciones
          </button>
          <button type="button" phx-click="run_support_job" phx-value-job="conditional_recovery">
            Revisar órdenes condicionales
          </button>
        </div>
      </section>

      <footer><a href="/players">Volver a jugadores</a></footer>
    </main>
    """
  end

  defp reload_data(socket) do
    data = Sync.ops_snapshot()

    if timer = socket.assigns.refresh_timer, do: Process.cancel_timer(timer)
    timer = if connected?(socket), do: :erlang.start_timer(@refresh_ms, self(), :refresh)

    assign(socket,
      db: data.db,
      readiness: data.readiness,
      health_info: Health.info(),
      health_checked_at: DateTime.utc_now(),
      refresh_timer: timer,
      table_counts:
        Enum.map(data.table_counts, fn {k, v} -> {Map.get(@table_labels, k, to_string(k)), v} end),
      primary_inventory_account: data.primary_inventory_account,
      queues: data.queues,
      queue_names: data.queue_names,
      football_data_configured: data.football_data_configured,
      fotmob_enabled: data.fotmob_enabled
    )
  end

  defp status_label(:ready), do: "Disponible"
  defp status_label(:degraded), do: "Degradado"
  defp status_label(:unavailable), do: "No disponible"

  defp status_class(:ready), do: "status-good"
  defp status_class(:unavailable), do: "status-bad"
  defp status_class(:degraded), do: "status-degraded"
end
