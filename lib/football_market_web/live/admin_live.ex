# Administration LiveViews:
#   * `FootballMarketWeb.AdministrationLive` (`/administration`) — strategies and market operations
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
    case BusinessMetrics.snapshot(Session.domain_actor(socket.assigns.actor)) do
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

  defp label(key) do
    %{
      quotes: "Cotizaciones",
      conditional_orders: "Órdenes de compra",
      portfolio_activity: "Actividad del portfolio",
      ingestion: "Importaciones",
      jobs: "Trabajos"
    }[key]
  end

  defp status("available"), do: "Con datos"
  defp status("empty"), do: "Sin actividad registrada"
  defp status(_), do: "No disponible"

  defp metric_label(key) do
    %{
      "performance_quotes" => "Cotizaciones de rendimiento",
      "requests_by_state" => "Solicitudes de cálculo",
      "by_status" => "Órdenes por estado",
      "purchases" => "Compras",
      "sales" => "Ventas",
      "count" => "Operaciones",
      "token_quantity" => "Tokens transferidos",
      "accepted_scopes" => "Ámbitos importados",
      "performance_records" => "Rendimientos importados",
      "by_state" => "Trabajos por estado",
      "pending" => "Pendientes",
      "executed" => "Ejecutadas",
      "cancelled" => "Canceladas",
      "expired" => "Vencidas",
      "rejected" => "Rechazadas",
      "successful" => "Exitosas",
      "retrying" => "Reintentando",
      "running" => "En curso",
      "no_quote" => "Sin cotización",
      "validation_failed" => "Con datos inválidos",
      "unsupported_strategy" => "Estrategia no disponible",
      "unreproducible" => "No reproducibles",
      "exhausted" => "Agotadas",
      "suspended" => "Suspendidos",
      "available" => "Disponibles",
      "scheduled" => "Programados",
      "executing" => "En ejecución",
      "retryable" => "Reintentables",
      "completed" => "Completados",
      "discarded" => "Descartados"
    }[to_string(key)] || to_string(key)
  end

  defp display_value(value) when is_map(value) do
    assigns = %{value: value}

    ~H"""
    <dl>
      <div :for={{key, nested} <- @value}>
        <dt>{metric_label(key)}</dt>
        <dd>{display_value(nested)}</dd>
      </div>
    </dl>
    """
  end

  defp display_value(value), do: to_string(value)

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
            <p class="section-description">
              Actividad agregada de cotizaciones, órdenes, portfolio, importaciones y trabajos.
            </p>
          </div>
        </header>
        <p :if={@unavailable} role="alert" id="business-metrics-unavailable">
          Las métricas no están disponibles ahora. Volvé a intentar más tarde.
        </p>
        <p :if={@stale} role="status" id="business-metrics-stale">
          No se pudo actualizar. Se muestran los últimos datos disponibles.
        </p>
        <p :if={!@unavailable}>
          Datos retenidos localmente, corte: {@metrics.as_of || "no disponible"}.
        </p>
        <div :if={!@unavailable} class="strategy-grid">
          <article
            :for={key <- [:quotes, :conditional_orders, :portfolio_activity, :ingestion, :jobs]}
            class="strategy-card"
          >
            <h2>{label(key)}</h2><p>{status(Map.fetch!(@metrics, key).status)}</p>
            {display_value(Map.fetch!(@metrics, key).counts)}
          </article>
        </div>
      </section>
    </.shell>
    """
  end
end

defmodule FootballMarketWeb.LocalAdminLive do
  @moduledoc "Development-only local operations LiveView (`/__local/ops`)."
  use FootballMarketWeb, :live_view

  alias FootballMarket.Sync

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
    if connected?(socket), do: Process.send_after(self(), :refresh, @refresh_ms)
    {:ok, socket |> assign(:notice, nil) |> reload_data()}
  end

  def handle_info(:refresh, socket) do
    Process.send_after(self(), :refresh, @refresh_ms)
    {:noreply, reload_data(socket)}
  end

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
          <p>Estado de PostgreSQL, catálogo y trabajos en segundo plano.</p>
        </div>
        <button type="button" phx-click="refresh">Actualizar</button>
      </header>

      <p :if={@notice} id="local-admin-notice" role="status">{@notice}</p>

      <section class="local-admin-panel">
        <h2>1 · Datos y servicios</h2>
        <p>
          PostgreSQL:
          <strong>{if(@db.status == :connected, do: "conectada", else: "no disponible")}</strong>
          <span :if={@db.name}> · {@db.name}</span>
        </p>
        <p>Redis: <strong>{@redis}</strong></p>
        <dl class="local-admin-counts">
          <div :for={{label, value} <- @table_counts}>
            <dt>{label}</dt><dd>{value}</dd>
          </div>
        </dl>
      </section>

      <section class="local-admin-panel">
        <h2>2 · Jobs</h2>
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

    assign(socket,
      db: data.db,
      redis: data.redis,
      table_counts:
        Enum.map(data.table_counts, fn {k, v} -> {Map.get(@table_labels, k, to_string(k)), v} end),
      primary_inventory_account: data.primary_inventory_account,
      queues: data.queues,
      queue_names: data.queue_names,
      football_data_configured: data.football_data_configured,
      fotmob_enabled: data.fotmob_enabled
    )
  end
end
