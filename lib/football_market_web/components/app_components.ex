defmodule FootballMarketWeb.WorkspaceComponents do
  @moduledoc false
  use FootballMarketWeb, :html
  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :src, :string, default: nil
  attr :class, :string, default: ""
  attr :loading, :string, default: "lazy", values: ["lazy", "eager"]

  def avatar(assigns) do
    ~H"""
    <span id={@id} class={["player-avatar", @class]} phx-hook="PlayerMedia" aria-hidden="true">
      <span class="avatar-fallback">{initials(@name)}</span>
      <img
        :if={@src}
        src={@src}
        alt=""
        loading={@loading}
        decoding="async"
        referrerpolicy="no-referrer"
        width="128"
        height="128"
      />
    </span>
    """
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :profile, :map, default: nil
  attr :subtitle, :string, default: nil

  def player_identity(assigns) do
    ~H"""
    <span class="player-identity">
      <.avatar id={@id} name={@name} src={@profile && @profile.photo} />
      <span class="identity-copy"><strong>{@name}</strong><small :if={@subtitle || @profile}>{@subtitle ||
        @profile.team}</small></span>
    </span>
    """
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :profile, :map, default: nil

  def club_identity(assigns) do
    ~H"""
    <span class="club-identity"><.avatar
      id={@id}
      name={@name}
      src={@profile && @profile.crest}
      class="club-crest"
    /><span>{@name}</span></span>
    """
  end

  defp initials(name),
    do: name |> String.split() |> Enum.take(2) |> Enum.map_join(&String.first/1)

  def profit_class(value) do
    case Decimal.compare(value, Decimal.new(0)) do
      :gt -> "profit-positive"
      :lt -> "profit-negative"
      :eq -> "profit-neutral"
    end
  end

  attr :quotes, :list, required: true

  def price_chart(assigns) do
    assigns = assign(assigns, :points, quote_points(assigns.quotes))

    ~H"""
    <div :if={@quotes != []} class="price-chart">
      <div class="chart-legend">
        <span><i></i> Créditos por token</span><span>{length(@quotes)} cotizaciones publicadas</span>
      </div>
      <svg
        viewBox="0 0 600 170"
        role="img"
        aria-label="Evolución de las cotizaciones publicadas, en orden cronológico"
      >
        <path d="M12 35H588 M12 85H588 M12 135H588" class="price-grid" />
        <polyline :if={length(@quotes) > 1} points={@points} class="price-line" />
        <circle :if={length(@quotes) == 1} cx="300" cy="85" r="5" class="price-dot" />
      </svg>
      <p :if={length(@quotes) == 1} class="muted">
        Primera cotización publicada. La evolución aparecerá con los próximos cierres.
      </p>
      <p :if={length(@quotes) > 1} class="muted">
        De la primera a la última cotización registrada. Consultá los valores exactos debajo.
      </p>
    </div>
    """
  end

  defp quote_points([]), do: ""

  defp quote_points(quotes) do
    values =
      quotes
      |> Enum.sort_by(& &1.effective_at, DateTime)
      |> Enum.map(&Decimal.to_float(&1.unit_price))

    low = Enum.min(values)
    span = max(Enum.max(values) - low, 1.0)

    values
    |> Enum.with_index()
    |> Enum.map_join(" ", fn {v, i} ->
      "#{12 + i * 576 / max(length(values) - 1, 1)},#{135 - (v - low) / span * 100}"
    end)
  end

  attr :actor, :map, required: true
  attr :destination, :string, required: true
  attr :credit_balance, :any, required: true
  attr :credit_balance_unavailable, :boolean, required: true
  attr :administrator, :boolean, default: false
  slot :inner_block, required: true

  def shell(assigns) do
    ~H"""
    <section id="workspace" phx-hook="WorkspaceSession">
      <div id="connection-notice" role="alert" hidden>Se perdió la conexión. Reconectando…</div>
      <div id="private-workspace" data-private-workspace>
        <a class="skip-link" href="#workspace-main">Saltar al contenido</a>
        <header class="workspace-sidebar">
          <a class="brand" href="/"><span class="brand-mark" aria-hidden="true">FM</span>
          Football Market</a>
          <p class="nav-caption">TU MERCADO</p>
          <nav aria-label="Espacio de trabajo">
            <.link
              :for={
                {path, label, icon} <- [
                  {"/players", "Jugadores", "hero-user-group"},
                  {"/ranking", "Ranking", "hero-trophy"},
                  {"/portfolio", "Portafolio", "hero-chart-pie"},
                  {"/transactions", "Operaciones", "hero-arrows-right-left"},
                  {"/conditional-orders", "Órdenes condicionales", "hero-adjustments-horizontal"}
                ]
              }
              navigate={path}
              aria-current={@destination == path && "page"}
            >
              <.icon name={icon} class="nav-icon" /><span>{label}</span>
            </.link>
            <.link
              navigate="/administration/audit-logs"
              aria-current={@destination == "/administration/audit-logs" && "page"}
            >
              <.icon name="hero-clipboard-document-list" class="nav-icon" /><span>Auditoría web</span>
            </.link>
            <a
              :if={@administrator}
              href="/administration"
              aria-current={@destination == "/administration" && "page"}
            >
              <.icon name="hero-cog-6-tooth" class="nav-icon" /><span>Administración</span>
            </a>
            <a
              :if={@administrator}
              href="/administration/business-metrics"
              aria-current={@destination == "/administration/business-metrics" && "page"}
            >
              <.icon name="hero-chart-bar" class="nav-icon" /><span>Métricas del negocio</span>
            </a>
          </nav>
          <div class="sidebar-note">
            <span class="sidebar-note-mark" aria-hidden="true">↗</span>
            <strong>Tu visión del juego.</strong><p>Cada posición empieza con un jugador.</p>
          </div>
          <div class="workspace-account">
            <div class="workspace-account-details">
              <span class="account-email">{@actor.email}</span>
              <span
                :if={!@credit_balance_unavailable}
                id="credit-balance"
                class="account-credit-balance"
              >
                Créditos disponibles: {Decimal.round(@credit_balance, 2) |> Decimal.to_string(:normal)}
              </span>
              <span
                :if={@credit_balance_unavailable}
                id="credit-balance-unavailable"
                role="alert"
              >
                Saldo de créditos no disponible
              </span>
            </div>
            <form method="post" action="/sign-out">
              <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
              <button>Cerrar sesión</button>
            </form>
          </div>
        </header>
        <div class="workspace-toolbar">
          <span><span class="status-dot"></span>Tu espacio de inversión</span><div>
            <.icon name="hero-wallet" class="button-icon" /><span :if={!@credit_balance_unavailable}>Disponible
            <strong>{money(@credit_balance)} créditos</strong></span><span :if={
              @credit_balance_unavailable
            }>Saldo no disponible</span>
          </div>
        </div>
        <main id="workspace-main" tabindex="-1">{render_slot(@inner_block)}</main>
        <footer class="workspace-footer">
          Football Market <span>Tokens de jugadores · Cotizaciones según rendimiento</span>
        </footer>
      </div>
    </section>
    """
  end

  attr :profile, :map, default: nil
  attr :card, :map, default: nil
  attr :quote, :map, default: nil
  attr :quote_window, :any, default: nil
  attr :error, :string, default: nil
  attr :request_key, :string, required: true
  attr :credit_balance, :any, default: nil
  attr :credit_balance_unavailable, :boolean, default: false
  attr :initial_recipient, :boolean, default: false
  attr :initial_recipient_unavailable, :boolean, default: false
  attr :trade_quantity, :string, default: ""
  attr :positions, :list, default: []
  attr :portfolio_unavailable, :boolean, default: false
  attr :issuer_inventory, :list, default: []
  attr :issuer_inventory_unavailable, :boolean, default: false
  attr :trade_error, :string, default: nil
  attr :notice, :string, default: nil
  attr :complete, :boolean, default: false
  attr :search_query, :string, default: ""
  attr :quote_history, :list, default: []
  attr :quote_recalculation_pending, :boolean, default: false
  attr :quote_history_unavailable, :boolean, default: false
  attr :quote_date, :string, default: ""
  attr :dated_quote, :any, default: nil
  attr :trade_record, :any, default: nil

  def player_card(assigns) do
    assigns = assign(assigns, :loading_stage, player_loading_stage(assigns.card, assigns.quote))

    ~H"""
    <p :if={@error} role="alert">{@error}</p>
    <article :if={@card} id="player-card">
      <header class={["player-hero", @loading_stage && "player-hero-preparing"]}>
        <div class={["player-hero-portrait", @loading_stage && "player-preparation-radar"]}>
          <span
            :if={@loading_stage}
            class="player-preparation-sweep"
            aria-hidden="true"
          ></span>
          <span
            :if={@loading_stage}
            class="player-preparation-orbit"
            aria-hidden="true"
          >
            <span></span><span></span>
          </span>
          <.avatar
            id={"hero-#{@card.player.id}"}
            name={@card.player.display_name}
            src={@profile && @profile.photo}
            class="hero-avatar"
            loading="eager"
          />
        </div>
        <div class="player-hero-identity">
          <div>
            <p class="eyebrow">PERFIL DEL JUGADOR</p><h1>{@card.player.display_name}</h1>
            <p class="player-subtitle">
              <span class="position-pill">{position_name(@card.player.position.code)}</span><span>{@card.player.team.season.league.name}</span>
            </p>
            <.club_identity
              id={"hero-club-#{@card.player.id}"}
              name={@card.player.team.name}
              profile={@profile}
            />
          </div>
        </div>
        <div :if={!@loading_stage} class="hero-market-value">
          <p class="eyebrow">
            {if performance_quote?(@quote),
              do: "COTIZACIÓN ACTUAL POR TOKEN",
              else: "VALOR INICIAL DE EMISIÓN"}
          </p>
          <p :if={@quote} id="player-quote">
            <strong>{money(@quote.unit_price)}</strong><span>créditos</span><small>Vigente desde {Calendar.strftime(
              @quote.effective_at,
              "%d/%m/%Y %H:%M UTC"
            )}</small>
          </p>
          <p :if={!@quote} id="player-quote-missing">Cotización pendiente</p>
          <p
            :if={@quote_recalculation_pending}
            id="quote-recalculation-pending"
            role="status"
          >
            El valor para la estrategia activa está en recálculo. Los precios anteriores siguen en el historial.
          </p>
          <span class="season-pill">Temporada {@card.player.team.season.start_year}–{@card.player.team.season.end_year}</span>
        </div>
        <.player_loading
          :if={@loading_stage}
          stage={@loading_stage}
          background={Map.get(@card, :statistics_wait_expired, false)}
          name={@card.player.display_name}
        />
      </header>
      <div :if={@loading_stage != :statistics} class="player-detail-grid">
        <div class="player-analysis">
          <section :if={is_map(@quote_window)} id="quote-window" class="surface-panel">
            <h2>Partidos de la cotización actual</h2>
            <p>
              Del {Calendar.strftime(@quote_window.from, "%d/%m/%Y")} al {Calendar.strftime(
                @quote_window.to,
                "%d/%m/%Y"
              )} · {case length(@quote_window.performances) do
                1 -> "1 partido"
                n -> "#{n} partidos"
              end}
            </p>
            <div
              class="table-scroll"
              tabindex="0"
              role="region"
              aria-label="Estadísticas de los partidos de la cotización"
            >
              <table>
                <thead>
                  <tr>
                    <th scope="col">Fecha (UTC)</th>
                    <th
                      :for={metric <- [:minutes_played | FootballMarket.Statistics.metrics()]}
                      scope="col"
                    >
                      {metric_name(metric)}
                    </th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={row <- @quote_window.performances}>
                    <th scope="row">{Calendar.strftime(row.match.kickoff_at, "%d/%m/%Y")}</th>
                    <td :for={metric <- [:minutes_played | FootballMarket.Statistics.metrics()]}>
                      {Map.fetch!(row, metric) || "Sin dato"}
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>
          <p :if={@quote_window == :unavailable} role="status">
            No se pudieron cargar los partidos de la cotización actual.
          </p>
          <section class="player-performance surface-panel">
            <div class="section-heading">
              <div>
                <p class="eyebrow">RENDIMIENTO</p><h2>La temporada en números</h2>
              </div><.icon name="hero-chart-bar" class="section-icon" />
            </div>
            <p
              :if={@card.statistics_status}
              id="player-scraping-status"
              class="statistics-notice"
              role="status"
            >
              <span class={"status-dot status-#{@card.statistics_status.refresh.state}"}></span>{scraping_status(
                @card.statistics_status.refresh
              )}
            </p>
            <dl :if={@card.statistics.recorded_match_count > 0} id="player-statistics">
              <div>
                <dt>Partidos registrados</dt><dd>{@card.statistics.recorded_match_count}</dd>
              </div>
              <div
                :for={metric <- [:minutes_played | FootballMarket.Statistics.metrics()]}
                data-metric={metric}
              >
                <% value = Map.get(@card.statistics, metric) %>
                <dt>{metric_name(metric)}</dt>
                <dd>
                  <%= if is_nil(value) do %>
                    <span class="player-statistic-missing" aria-hidden="true">—</span>
                    <small class="player-statistic-coverage">Sin dato</small>
                  <% else %>
                    {value}
                    <small class="player-statistic-coverage">
                      {metric_coverage_label(@card.statistics.metric_coverage[metric])}
                    </small>
                  <% end %>
                </dd>
              </div>
            </dl>
            <p
              :if={@card.statistics.recorded_match_count > 0}
              id="player-statistics-coverage"
              class="coverage-note"
            >
              Partidos registrados para esta temporada; la cobertura puede ser parcial.
            </p>
            <p
              :if={@card.statistics.recorded_match_count == 0}
              id="player-statistics-unavailable"
              class="empty-inline"
            >
              <.icon name="hero-clock" class="section-icon" />{empty_statistics_message(@card)}<span :if={
                !@quote
              }> No se pueden operar tokens por ahora.</span>
            </p>
          </section>
          <section id="quote-history">
            <div class="section-heading">
              <div>
                <p class="eyebrow">EVOLUCIÓN DEL VALOR</p><h2>Historial de cotizaciones</h2>
              </div><span class="status-badge">Créditos / token</span>
            </div>
            <.price_chart quotes={@quote_history} />
            <form phx-submit="quote_date">
              <label for="quote-history-date">Buscar cotización al cierre de una fecha</label>
              <input id="quote-history-date" type="date" name="date" value={@quote_date} required />
              <button type="submit" phx-disable-with="Consultando…">Consultar fecha</button>
            </form>
            <p :if={@dated_quote == :invalid} role="alert">
              Ingresá una fecha válida con formato AAAA-MM-DD.
            </p>
            <p :if={@dated_quote == :missing} role="status">No hay cotización para esa fecha.</p>
            <p :if={@dated_quote == :unavailable} role="alert">
              La consulta de cotización no está disponible temporalmente.
            </p>
            <p :if={@dated_quote not in [nil, :missing, :invalid, :unavailable]} role="status">
              Cotización al {@quote_date}: {money(@dated_quote.unit_price)} créditos · vigente desde {timestamp(
                @dated_quote.effective_at
              )}.
            </p>
            <details :if={is_map(@dated_quote)} id="dated-quote-provenance">
              <summary>Procedencia de la cotización consultada</summary>
              <.quote_details quote={@dated_quote} />
            </details>
            <p :if={@quote_history_unavailable} id="quote-history-unavailable" role="alert">
              El historial de cotizaciones no está disponible temporalmente.
            </p>
            <p :if={@quote_history == [] && !@quote_history_unavailable} id="quote-history-empty">
              No hay cotizaciones registradas.
            </p>
            <details :if={@quote} id="quote-provenance">
              <summary>Procedencia de la cotización actual</summary>
              <.quote_details quote={@quote} />
            </details>
            <details :if={@quote_history != []}>
              <summary>Ver {length(@quote_history)} cotizaciones</summary>
              <ol>
                <li :for={item <- @quote_history}>
                  <strong>{money(item.unit_price)} créditos</strong>
                  · {timestamp(item.effective_at)}
                  <details>
                    <summary>Procedencia</summary><.quote_details quote={item} />
                  </details>
                </li>
              </ol>
            </details>
          </section>
        </div>
        <aside class="trade-panel surface-panel" aria-label="Operar tokens">
          <div class="section-heading">
            <div>
              <p class="eyebrow">TU PRÓXIMO MOVIMIENTO</p><h2>Comprar o vender</h2>
            </div><.icon name="hero-arrows-right-left" class="section-icon" />
          </div>
          <div :if={@credit_balance && !@credit_balance_unavailable} class="ticket-balance">
            <span>Saldo disponible</span><strong>{money(@credit_balance)} créditos</strong>
          </div>
          <section id="player-position-summary" aria-label="Tu posición en este jugador">
            <h3>Tu posición</h3>
            <%= cond do %>
              <% @initial_recipient_unavailable ||
               (@initial_recipient && @issuer_inventory_unavailable) ||
               (!@initial_recipient && @portfolio_unavailable) -> %>
                <p id="player-position-unavailable" role="alert">
                  Tus tenencias no están disponibles temporalmente.
                </p>
              <% @initial_recipient -> %>
                <%= if item = Enum.find(@issuer_inventory, &(&1.player_id == @card.player.id)) do %>
                  <p><strong>{item.quantity} tokens</strong> del inventario inicial</p>
                <% else %>
                  <p>Todavía no tenés tokens de este jugador.</p>
                <% end %>
              <% position = Enum.find(@positions, &(&1.player_id == @card.player.id)) -> %>
                <p>
                  <strong>{position.quantity} tokens</strong><span :if={@quote}> · Valor estimado {money(
                    Decimal.mult(@quote.unit_price, position.quantity)
                  )} créditos</span>
                </p>
              <% true -> %>
                <p>Todavía no tenés tokens de este jugador.</p>
            <% end %>
          </section>
          <a
            :if={
              @quote && performance_quote?(@quote) && !@initial_recipient &&
                !@initial_recipient_unavailable
            }
            href={~p"/conditional-orders?player_id=#{@card.player.id}"}
            class="conditional-trade-link"
          ><.icon name="hero-adjustments-horizontal" class="button-icon" /> Crear orden condicional</a>
          <p :if={@initial_recipient} id="initial-issuer-trade-note" class="statistics-notice">
            Esta cuenta emitió los tokens iniciales. Otros usuarios pueden comprarlos de su inventario; esta cuenta no puede operar sus propios tokens.
          </p>
          <p
            :if={
              !@loading_stage &&
                ((@quote && !performance_quote?(@quote)) ||
                   (@card.statistics.recorded_match_count > 0 && !@quote &&
                      !@quote_recalculation_pending))
            }
            id="player-performance-quote-unavailable"
            class="statistics-notice"
            role="status"
          >
            {if @card.statistics.recorded_match_count > 0,
              do:
                "Ya tenemos sus estadísticas, pero aún no se pudo generar una cotización de rendimiento.",
              else: "No hay una cotización de rendimiento disponible."} No se pueden comprar tokens hasta que se publique una cotización positiva.
          </p>
          <p
            :if={@initial_recipient_unavailable}
            id="initial-issuer-check-unavailable"
            role="alert"
          >
            No se pueden operar tokens temporalmente porque no pudimos verificar el tipo de cuenta.
          </p>
          <form
            :if={@quote && !@complete && !@initial_recipient && !@initial_recipient_unavailable}
            id="trade-form"
            phx-submit="trade"
            phx-change="trade_preview"
          >
            <input type="hidden" name="request_key" value={@request_key} />
            <p
              :if={@credit_balance_unavailable}
              id="player-card-credit-balance-unavailable"
              role="alert"
            >
              No se pudo consultar el saldo; la compra no está disponible temporalmente.
            </p>
            <label for="trade-quantity">Cantidad de tokens</label>
            <input
              id="trade-quantity"
              name="quantity"
              type="number"
              min="1"
              step="1"
              placeholder="Ingresá un número entero"
              value={@trade_quantity}
              required
            />
            <p id="trade-estimate" class="trade-estimate">
              Importe estimado:
              <strong>{estimated_total(@trade_quantity, @quote.unit_price)} créditos</strong>
            </p>
            <div id="trade-actions">
              <button
                type="submit"
                name="side"
                value="buy"
                phx-disable-with="Comprando…"
                class="trade-action-buy"
                disabled={@credit_balance_unavailable || !performance_quote?(@quote)}
              >Comprar tokens</button>
              <button
                type="submit"
                name="side"
                value="sell"
                phx-disable-with="Vendiendo…"
                class="trade-action-sell"
                disabled={Enum.find(@positions, &(&1.player_id == @card.player.id)) == nil}
              >Vender tokens</button>
            </div>
          </form>
          <p :if={@trade_error} id="trade-error" role="alert">{@trade_error}</p>
          <p :if={@notice} id="trade-notice" role="status">
            <.icon name="hero-check-circle" class="feedback-icon" />{@notice}
          </p>
          <details :if={@complete && @trade_record} id="trade-confirmation">
            <summary>Detalles de la operación confirmada</summary>
            <dl>
              <dt>Jugador</dt><dd>{@card.player.display_name}</dd>
              <dt>Tipo</dt><dd>
                {if @trade_record.type in ["sale", "sell"], do: "Venta", else: "Compra"}
              </dd>
              <dt>Cantidad</dt><dd>{@trade_record.quantity}</dd>
              <dt>Precio unitario</dt><dd>{money(@trade_record.unit_price)} créditos</dd>
              <dt>Total</dt><dd>{money(@trade_record.total)} créditos</dd>
              <dt>Completada</dt><dd>{timestamp(@trade_record.completed_at)}</dd>
              <dt>Cotización efectiva</dt><dd>{timestamp(@trade_record.quote_effective_at)}</dd>
              <dt>Operación</dt><dd><code>{@trade_record.id}</code></dd>
              <dt>Referencia de solicitud</dt><dd><code>{@trade_record.request_key}</code></dd>
              <dt>Cotización</dt><dd><code>{@trade_record.quote_id}</code></dd>
              <dt>Estrategia</dt><dd>
                {strategy_name(@trade_record.rule_id)} · versión {@trade_record.rule_version}
              </dd>
              <dt>Configuración</dt><dd><code>{@trade_record.configuration_version_id}</code></dd>
              <dt>Mapeo</dt><dd><code>{@trade_record.mapping_id}</code></dd>
              <dt>Secuencia de rendimiento</dt><dd>{@trade_record.performance_sequence}</dd>
            </dl>
          </details>
          <button
            :if={@complete}
            id="new-trade"
            class="secondary-button"
            phx-click="new_trade"
          >Nueva operación</button>
          <p class="trade-footnote">
            <.icon name="hero-lock-closed" class="button-icon" />Operaciones al precio vigente. Revisá el importe antes de confirmar.
          </p>
        </aside>
      </div>
    </article>
    """
  end

  defp scraping_status(%{reason: "unsupported_capability"}),
    do: "La fuente no ofrece cobertura verificable para este período."

  defp scraping_status(%{reason: "invalid_response"}),
    do: "La fuente devolvió evidencia inconsistente; no se aceptaron estadísticas."

  defp scraping_status(%{reason: "access_refused"}),
    do: "El acceso a la fuente no está autorizado o fue denegado."

  defp scraping_status(%{reason: reason})
       when reason in ["timeout", "unavailable", "rate_limited"],
       do:
         "La fuente no está disponible temporalmente. La actualización se reintentará más tarde."

  defp scraping_status(%{state: "busy"}), do: "Preparación pendiente de trabajo en curso."

  defp scraping_status(%{state: "queued"}), do: "Actualización de estadísticas en cola."

  defp scraping_status(%{state: state}) when state in ["executing", "retry_wait"],
    do: "Actualizando estadísticas del jugador."

  defp scraping_status(%{state: "idle"}), do: "Estadísticas actualizadas para esta temporada."

  defp scraping_status(%{state: "unconfigured"}),
    do: "Actualización automática no configurada para este jugador."

  defp scraping_status(%{state: "unavailable"}),
    do: "No se pudo iniciar la actualización de estadísticas."

  defp scraping_status(%{state: "blocked"}),
    do: "La actualización de estadísticas necesita revisión."

  defp scraping_status(%{state: "cooldown"}), do: "La actualización se reintentará más tarde."
  defp scraping_status(_), do: "Estado de actualización de estadísticas no disponible."

  defp player_loading_stage(
         %{
           statistics: %{recorded_match_count: 0},
           statistics_status: %{refresh: %{state: state}}
         },
         _quote
       )
       when state in ["queued", "executing", "retry_wait", "busy", "cooldown"],
       do: :statistics

  defp player_loading_stage(%{statistics_status: %{valuation: %{state: state}}}, quote)
       when state in ["pending", "running"] do
    if !performance_quote?(quote), do: :quote
  end

  defp player_loading_stage(_, _), do: nil

  attr :stage, :atom, required: true
  attr :background, :boolean, required: true
  attr :name, :string, required: true

  defp player_loading(assigns) do
    ~H"""
    <section
      id="player-preparation"
      class="player-preparation"
      aria-label="Preparación de la ficha"
    >
      <div class="player-preparation-content">
        <div id="player-preparation-announcement" role="status">
          <h2 id={
            if @stage == :statistics,
              do: "player-statistics-preparing",
              else: "player-quote-preparing"
          }>
            {if @stage == :statistics,
              do: "Buscando los datos de #{@name}",
              else: "Calculando su primera cotización"}
          </h2>
          <p :if={!@background && @stage == :statistics}>
            Estamos buscando y verificando sus partidos. La ficha se actualizará sola cuando tengamos resultados.
          </p>
          <p :if={!@background && @stage == :quote}>
            Ya tenemos sus estadísticas. Si el cálculo da un precio válido, vas a poder operar desde esta ficha.
          </p>
          <p :if={@background}>
            La preparación sigue en segundo plano. Podés seguir explorando y volver a esta ficha cuando quieras.
          </p>
        </div>
        <div class="player-preparation-progress" aria-hidden="true">
          <span class="player-preparation-scan"></span>
        </div>
        <ol class="player-preparation-steps">
          <li aria-current={if @stage == :statistics, do: "step"}>
            {if @stage == :quote, do: "Estadísticas verificadas", else: "Verificar estadísticas"}
          </li>
          <li aria-current={if @stage == :quote, do: "step"}>Calcular primera cotización</li>
        </ol>
      </div>
    </section>
    """
  end

  defp empty_statistics_message(%{statistics_status: %{freshness: "fresh"}}),
    do: "Sin participaciones verificadas en este período"

  defp empty_statistics_message(%{statistics_status: %{refresh: refresh}}),
    do: scraping_status(refresh)

  defp empty_statistics_message(_),
    do: "Todavía no hay estadísticas cargadas para esta temporada."

  attr :quote, :map, required: true

  def quote_details(assigns) do
    ~H"""
    <dl>
      <dt>Precio unitario</dt><dd>{money(@quote.unit_price)} créditos</dd>
      <dt>Vigente desde</dt><dd>{timestamp(@quote.effective_at)}</dd>
      <dt>Identificador</dt><dd><code>{@quote.id}</code></dd>
      <dt>Estrategia</dt><dd>{strategy_name(@quote.rule_id)} · versión {@quote.rule_version}</dd>
      <dt>Configuración</dt><dd><code>{@quote.configuration_version_id}</code></dd>
      <dt>Mapeo</dt><dd><code>{@quote.mapping_id}</code></dd>
      <dt>Cálculo</dt><dd><code>{@quote.calculation_id}</code></dd>
      <dt>Secuencia de rendimiento</dt><dd>{@quote.performance_sequence}</dd>
      <dt>Fuente</dt><dd>{quote_source(@quote)}</dd>
      <dt>Registrada</dt><dd>{timestamp(@quote.inserted_at)}</dd>
    </dl>
    """
  end

  attr :ranking, :map, default: nil
  attr :error, :string, default: nil
  attr :profiles, :map, default: %{}

  def ranking_view(assigns) do
    ~H"""
    <section id="ranking">
      <header class="page-heading">
        <div>
          <p class="eyebrow">LOS PROTAGONISTAS DEL MERCADO</p><h1>Ranking de estrategia activa</h1><p class="section-description">
            Rendimiento en la cancha. Valor en tu portafolio.
          </p>
        </div><.link navigate="/players" class="secondary-button">Explorar jugadores
        <.icon name="hero-arrow-up-right" class="button-icon" /></.link>
      </header>
      <p :if={@error} role="alert">{@error}</p>
      <div :if={!@ranking && !@error} id="ranking-unavailable" class="empty-state">
        <.icon name="hero-trophy" class="empty-symbol" /><h2>
          El ranking todavía no está disponible
        </h2><p>Se mostrará cuando haya una estrategia de cotización activa.</p><.link
          class="text-link"
          navigate="/players"
        >Explorar jugadores →</.link>
      </div>
      <div :if={@ranking}>
        <div id="ranking-strategy">
          <span><span class="status-dot"></span>Estrategia activa:
          <strong>{strategy_name(@ranking.configuration.strategy_id)}</strong>
          · Fórmula {@ranking.configuration.formula_version}</span><span>{length(@ranking.entries)} jugadores con cotización</span>
        </div>
        <p :if={@ranking.entries == []} id="ranking-empty">
          No hay cotizaciones válidas para la estrategia activa.
        </p>
        <div
          :if={@ranking.entries != []}
          class="ranking-podium"
          aria-label="Los tres primeros puestos"
        >
          <.link
            :for={{entry, index} <- Enum.with_index(Enum.take(@ranking.entries, 3), 1)}
            navigate={~p"/players?player_id=#{entry.player_id}"}
            class={["podium-card", index == 1 && "podium-leader"]}
          >
            <div class="podium-top">
              <span class="podium-place">0{index}</span><span :if={index == 1} class="leader-label"><.icon
                name="hero-trophy"
                class="button-icon"
              />LÍDER DEL RANKING</span><span :if={index > 1} class="muted">DESTACADO</span>
            </div>
            <.avatar
              id={"podium-#{entry.player_id}"}
              name={entry.player_name}
              src={get_in(@profiles, [entry.player_id, :photo])}
              class="podium-avatar"
            />
            <h2>{entry.player_name}</h2><p>
              {get_in(@profiles, [entry.player_id, :team]) || "Jugador del mercado"}
            </p>
            <div class="podium-price">
              <strong>{money(entry.unit_price)}</strong><span>créditos / token</span><.icon
                name="hero-arrow-up-right"
                class="button-icon"
              />
            </div>
          </.link>
        </div>
        <section
          :if={@ranking.entries != []}
          class="ranking-board"
          aria-label="Clasificación completa"
        >
          <div class="section-heading">
            <h2>La clasificación</h2><span class="muted">Ordenada por valor del token</span>
          </div>
          <div class="ranking-column-labels" aria-hidden="true">
            <span>#</span><span>Jugador</span><span>Club y liga</span><span>Valor por token</span>
          </div>
          <ol id="ranking-entries">
            <li
              :for={{entry, index} <- Enum.with_index(@ranking.entries, 1)}
              id={"ranking-player-#{entry.player_id}"}
            >
              <div class="ranking-row">
                <span class={["rank-number", index <= 3 && "rank-leading"]}>{index}</span>
                <.link
                  navigate={~p"/players?player_id=#{entry.player_id}"}
                  class="ranking-player-link"
                ><.avatar
                  id={"rank-#{entry.player_id}"}
                  name={entry.player_name}
                  src={get_in(@profiles, [entry.player_id, :photo])}
                /><strong>{entry.player_name}</strong></.link>
                <div class="ranking-club">
                  <.club_identity
                    id={"rank-club-#{entry.player_id}"}
                    name={get_in(@profiles, [entry.player_id, :team]) || "Club no disponible"}
                    profile={Map.get(@profiles, entry.player_id)}
                  /><small>{get_in(@profiles, [entry.player_id, :league])}</small>
                </div>
                <div class="ranking-value">
                  <strong>{money(entry.unit_price)}</strong><span>créditos</span>
                </div>
              </div>
              <details class="ranking-reference">
                <summary>Referencia de cotización</summary><p>
                  {money(entry.unit_price)} créditos por token · Efectiva {timestamp(
                    entry.effective_at
                  )} · {strategy_name(@ranking.configuration.strategy_id)} · versión {@ranking.configuration.formula_version}. Fuente: rendimiento deportivo.
                </p>
                <dl>
                  <dt>Cotización</dt><dd><code>{entry.quote_id}</code></dd>
                  <dt>Configuración</dt><dd><code>{@ranking.configuration.id}</code></dd>
                </dl>
              </details>
            </li>
          </ol>
        </section>
      </div>
    </section>
    """
  end

  def metric_name(metric) do
    %{
      minutes_played: "Minutos jugados",
      goals: "Goles",
      assists: "Asistencias",
      shots_on_target: "Tiros al arco",
      tackles: "Entradas",
      interceptions: "Intercepciones",
      saves: "Atajadas",
      goals_conceded: "Goles recibidos en cancha",
      yellow_cards: "Tarjetas amarillas",
      red_cards: "Tarjetas rojas"
    }[metric]
  end

  def metric_coverage_label(%{status: "complete", known_match_count: known}),
    do: "#{known} partidos con datos"

  def metric_coverage_label(%{
        status: "partial",
        known_match_count: known,
        unknown_match_count: unknown
      }),
      do: "Cobertura parcial: #{known} con datos, #{unknown} desconocidos"

  def metric_coverage_label(_), do: "Sin datos disponibles"

  def role_name(role),
    do:
      %{
        overall: "General",
        goalkeeper: "Arquero",
        defender: "Defensor",
        midfielder: "Mediocampista",
        forward: "Delantero"
      }[role]

  def strategy_name("balanced"), do: "Equilibrada"
  def strategy_name("position_aware"), do: "Por posición"
  def strategy_name("initial_issuance"), do: "Emisión inicial"
  def strategy_name(value), do: value

  defp performance_quote?(%{
         calculation_id: calculation_id,
         configuration_version_id: configuration_version_id,
         mapping_id: mapping_id,
         performance_sequence: sequence
       }),
       do:
         not is_nil(calculation_id) and not is_nil(configuration_version_id) and
           not is_nil(mapping_id) and is_integer(sequence) and sequence > 0

  defp performance_quote?(_), do: false

  defp quote_source(%{rule_id: "initial_issuance"}), do: "Emisión inicial del mercado"
  defp quote_source(_), do: "Rendimiento deportivo registrado"

  def position_name("GK"), do: "Arquero"
  def position_name("DEF"), do: "Defensor"
  def position_name("DF"), do: "Defensor"
  def position_name("MID"), do: "Mediocampista"
  def position_name("MF"), do: "Mediocampista"
  def position_name("FWD"), do: "Delantero"
  def position_name("FW"), do: "Delantero"
  def position_name(value), do: value

  defp money(value), do: value |> Decimal.round(2) |> Decimal.to_string(:normal)
  defp timestamp(nil), do: "Sin datos"
  defp timestamp(value), do: Calendar.strftime(value, "%Y-%m-%d %H:%M:%S UTC")

  defp estimated_total(quantity, unit_price) do
    case Integer.parse(quantity) do
      {amount, ""} when amount > 0 -> money(Decimal.mult(unit_price, amount))
      _ -> "—"
    end
  end

  attr :heading, :string, required: true

  def unavailable(assigns) do
    ~H"""
    <h1>{@heading}</h1>
    <p>
      Esta sección todavía no está disponible. Se agregarán más funciones en futuras actualizaciones.
    </p>
    """
  end

  attr :kind, :string, required: true

  def recovery(assigns) do
    ~H"""
    <main>
      <h1>{@kind}</h1><p role="alert">Este contenido no está disponible.</p><a href="/portfolio">Volver al espacio de trabajo</a><a href="/sign-in">Iniciar sesión</a>
    </main>
    """
  end
end

defmodule FootballMarketWeb.PortfolioComponents do
  @moduledoc false
  use FootballMarketWeb, :html

  attr :allocation, :map, default: nil
  attr :allocation_unavailable, :boolean, default: false
  attr :history, :map, default: nil
  attr :history_unavailable, :boolean, default: false

  def portfolio_charts(assigns) do
    ~H"""
    <section id="portfolio-charts" aria-labelledby="portfolio-charts-heading">
      <h2 id="portfolio-charts-heading">Gráficos del portafolio</h2>
      <section id="allocation-chart" aria-labelledby="allocation-heading">
        <h3 id="allocation-heading">Distribución actual</h3>
        <p :if={@allocation_unavailable} role="alert">
          La distribución no está disponible temporalmente. Probá de nuevo en unos instantes.
        </p>
        <div :if={@allocation}>
          <p :if={@allocation.positions == []} id="allocation-empty">
            No hay posiciones para mostrar.
          </p>
          <ol :if={@allocation.positions != []} class="allocation-bars">
            <li :for={position <- @allocation.positions}>
              <span class="allocation-player">{position.player_name}</span>
              <span class="allocation-track" aria-hidden="true">
                <span class="allocation-fill" style={allocation_style(position.weight)}></span>
              </span>
              <span class="allocation-value">
                {if is_nil(position.weight), do: "Sin datos", else: percent(position.weight)}
              </span>
            </li>
          </ol>
          <p :if={@allocation.positions != [] && !@allocation.totals.valuation_complete}>
            La distribución estará disponible cuando todos tus jugadores tengan una cotización actual.
          </p>
          <p :if={@allocation.positions != []} class="chart-as-of">
            Distribución al {timestamp(@allocation.as_of)} · Porcentaje del valor de mercado
          </p>
        </div>
      </section>

      <section id="portfolio-history" aria-labelledby="history-heading">
        <h3 id="history-heading">Historial diario del portafolio</h3>
        <p :if={@history_unavailable} role="alert">
          El historial del portafolio no está disponible temporalmente. Probá de nuevo en unos instantes.
        </p>
        <div :if={@history && !has_historical_activity?(@history.points)} id="history-empty">
          <p>Todavía no hay movimientos. Las compras y ventas realizadas aparecerán acá.</p>
        </div>
        <div :if={@history && has_historical_activity?(@history.points)}>
          <.history_chart
            :for={{metric, label} <- history_metrics()}
            points={@history.points}
            metric={metric}
            label={label}
          />
          <p class="chart-as-of">
            Valores diarios del {@history.from} al {@history.to} (UTC). Cada punto corresponde al cierre del día; el día actual es parcial.
          </p>
        </div>
      </section>
    </section>
    """
  end

  attr :allocation, :map, default: nil
  attr :portfolio_history, :map, default: nil

  def portfolio_tables(assigns) do
    ~H"""
    <div
      :if={@allocation}
      class="table-scroll"
      role="region"
      aria-label="Distribución de posiciones"
      tabindex="0"
    >
      <dl
        id="portfolio-allocation-totals"
        class="portfolio-metrics"
        aria-label="Totales de distribución en créditos"
      >
        <div class="portfolio-metric">
          <dt>Valor de mercado</dt><dd>{exact_money(@allocation.totals.market_value)}</dd>
        </div>
        <div class="portfolio-metric">
          <dt>Costo base</dt><dd>{exact_money(@allocation.totals.cost_basis)}</dd>
        </div>
        <div class="portfolio-metric">
          <dt>Compras</dt><dd>{exact_money(@allocation.totals.purchase_expenditure)}</dd>
        </div>
        <div class="portfolio-metric">
          <dt>Ventas</dt><dd>{exact_money(@allocation.totals.sale_proceeds)}</dd>
        </div>
        <div class="portfolio-metric">
          <dt>Invertido neto</dt><dd>{exact_money(@allocation.totals.net_invested)}</dd>
        </div>
        <div class="portfolio-metric">
          <dt>Realizada</dt><dd>{exact_money(@allocation.totals.realized_profit_loss)}</dd>
        </div>
        <div class="portfolio-metric">
          <dt>No realizada</dt><dd>{exact_money(@allocation.totals.unrealized_profit_loss)}</dd>
        </div>
        <div class="portfolio-metric">
          <dt>Resultado total</dt><dd>{exact_money(@allocation.totals.total_profit_loss)}</dd>
        </div>
        <div class="portfolio-metric">
          <dt>Valuación</dt><dd>
            {if @allocation.totals.valuation_complete, do: "Completa", else: "Incompleta"}
          </dd>
        </div>
      </dl>
      <p
        :if={!@allocation.totals.valuation_complete}
        id="allocation-missing-quotes"
        role="status"
      >
        Cotización pendiente para: {Enum.join(
          @allocation.totals.missing_quote_player_ids,
          ", "
        )}. Los valores faltantes se muestran como huecos.
      </p>
      <table :if={@allocation.positions != []} id="portfolio-allocation-table">
        <caption>Distribución actual del portafolio · {timestamp(@allocation.as_of)}</caption>
        <thead>
          <tr>
            <th>Jugador</th><th>Cantidad</th><th>Costo promedio</th><th>Costo base</th><th>
              Valor de mercado
            </th><th>
              Ganancia/pérdida realizada
            </th><th>No realizada</th><th>Peso</th><th>Cotización</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={item <- @allocation.positions}>
            <th scope="row">
              <a href={~p"/players?player_id=#{item.player_id}"}>{item.player_name}</a>
            </th>
            <td>{item.quantity}</td><td>{exact_money(item.average_unit_cost)}</td><td>
              {exact_money(item.cost_basis)}
            </td><td>
              {exact_money(item.market_value)}
            </td><td>{exact_money(item.realized_profit_loss)}</td><td>
              {exact_money(item.unrealized_profit_loss)}
            </td><td>
              {if item.weight,
                do: exact_money(Decimal.mult(item.weight, Decimal.new(100))) <> "%",
                else: "Sin datos"}
            </td>
            <td>
              <details>
                <summary>Ver cotización</summary><p :if={item.quote}>
                  {exact_money(item.quote.unit_price)} créditos por token · vigente desde {timestamp(
                    item.quote.effective_at
                  )}
                </p>
                <dl :if={item.quote}>
                  <dt>Cotización</dt><dd><code>{item.quote.id}</code></dd>
                  <dt>Secuencia de rendimiento</dt><dd>{item.quote.performance_sequence}</dd>
                </dl>
                <p :if={!item.quote}>Sin cotización disponible</p>
              </details>
            </td>
          </tr>
        </tbody>
        <tfoot>
          <tr>
            <th>Totales</th><td></td><td></td><td>
              {exact_money(@allocation.totals.cost_basis)}
            </td><td>
              {exact_money(@allocation.totals.market_value)}
            </td><td>{exact_money(@allocation.totals.realized_profit_loss)}</td><td>
              {exact_money(@allocation.totals.unrealized_profit_loss)}
            </td><td></td><td>
              Resultado total: {exact_money(@allocation.totals.total_profit_loss)}
            </td>
          </tr>
        </tfoot>
      </table>
    </div>
    <details
      :if={@portfolio_history && @portfolio_history.points != []}
      id="portfolio-history-details"
      class="portfolio-data-details"
    >
      <summary>Ver historial diario completo <span>Valores y detalle de cada día</span></summary>
      <div
        class="table-scroll"
        role="region"
        aria-label="Historial diario del portafolio"
        tabindex="0"
      >
        <table id="portfolio-history-table">
          <caption>
            Historial diario · {@portfolio_history.from} a {@portfolio_history.to} ({@portfolio_history.timezone}) · consultado {timestamp(
              @portfolio_history.as_of
            )}
          </caption>
          <thead>
            <tr>
              <th>Día (UTC)</th><th>Corte</th><th>Valor de mercado</th><th>Costo base</th><th>
                Compras
              </th><th>
                Ventas
              </th><th>Invertido neto</th><th>Realizada</th><th>No realizada</th><th>Total</th><th>
                Valuación
              </th><th>Jugadores sin cotización</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={point <- @portfolio_history.points}>
              <th scope="row">{point.date}</th><td>{daily_cutoff(point)}</td><td>
                {exact_money(point.market_value)}
              </td><td>
                {exact_money(point.cost_basis)}
              </td><td>{exact_money(point.purchase_expenditure)}</td><td>
                {exact_money(point.sale_proceeds)}
              </td><td>{exact_money(point.net_invested)}</td><td>
                {exact_money(point.realized_profit_loss)}
              </td><td>{exact_money(point.unrealized_profit_loss)}</td><td>
                {exact_money(point.total_profit_loss)}
              </td><td>
                {if point.valuation_complete, do: "Completa", else: "Incompleta"}{if point.partial,
                  do: " · parcial",
                  else: ""}
              </td><td>
                {if point.missing_quote_player_ids == [],
                  do: "—",
                  else: Enum.join(point.missing_quote_player_ids, ", ")}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </details>
    """
  end

  attr :points, :list, required: true
  attr :metric, :atom, required: true
  attr :label, :string, required: true

  def history_chart(assigns) do
    assigns = assign(assigns, :path, chart_path(assigns.points, assigns.metric))

    ~H"""
    <section class="history-chart" id={"history-chart-#{@metric}"}>
      <h4>{@label}</h4>
      <svg
        viewBox="0 0 620 200"
        role="img"
        aria-labelledby={"#{@metric}-title #{@metric}-description"}
      >
        <title id={"#{@metric}-title"}>{@label} por día</title>
        <desc id={"#{@metric}-description"}>
          Valores diarios en créditos. Los importes que dependen de una cotización faltante aparecen como espacios.
        </desc>
        <line x1="32" y1="170" x2="608" y2="170" class="chart-axis" />
        <path :if={@path != ""} d={@path} class="chart-line" />
        <text x="32" y="192">{first_chart_date(@points)}</text>
        <text x="608" y="192" text-anchor="end">{last_chart_date(@points)}</text>
      </svg>
      <p class="chart-scale">{chart_scale(@points, @metric)}</p>
      <details>
        <summary>Ver valores diarios de {@label} (UTC)</summary>
        <div class="table-scroll chart-table">
          <table>
            <caption>{@label} · Créditos</caption>
            <thead>
              <tr>
                <th scope="col">Día (UTC)</th><th scope="col">Valor</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={point <- @points}>
                <th scope="row">
                  {point.date}{if Map.get(point, :partial, false),
                    do: " · parcial hasta " <> Calendar.strftime(point.cutoff_at, "%H:%M UTC"),
                    else: ""}
                </th>
                <td>{chart_value(Map.get(point, @metric))}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </details>
    </section>
    """
  end

  defp history_metrics do
    [
      {:market_value, "Valor de mercado del portafolio"},
      {:realized_profit_loss, "Ganancia/pérdida realizada"},
      {:unrealized_profit_loss, "Ganancia/pérdida no realizada"}
    ]
  end

  defp has_historical_activity?(points) do
    Enum.any?(points, fn point ->
      Decimal.positive?(point.purchase_expenditure) or Decimal.positive?(point.sale_proceeds)
    end)
  end

  defp allocation_style(nil), do: "width: 0%"

  defp allocation_style(weight) do
    percentage = weight |> Decimal.mult(Decimal.new(100)) |> Decimal.to_float()
    "width: #{min(max(percentage, 0.0), 100.0)}%"
  end

  defp percent(weight) do
    weight
    |> Decimal.mult(Decimal.new(100))
    |> Decimal.round(1, :half_up)
    |> Decimal.to_string(:normal)
    |> Kernel.<>("%")
  end

  defp chart_path(points, metric) do
    values = Enum.map(points, &Map.get(&1, metric))

    case chart_bounds(values) do
      nil ->
        ""

      {minimum, maximum} ->
        scale = {minimum, maximum, max(length(values) - 1, 1)}

        values
        |> Enum.with_index()
        |> Enum.chunk_by(fn {value, _index} -> is_nil(value) end)
        |> Enum.reject(&missing_chart_segment?/1)
        |> Enum.map_join(" ", &chart_segment_path(&1, scale))
    end
  end

  defp chart_bounds(values) do
    known = Enum.reject(values, &is_nil/1)

    case known do
      [] ->
        nil

      values ->
        floats = Enum.map(values, &Decimal.to_float/1)
        {Enum.min(floats), Enum.max(floats)}
    end
  end

  defp missing_chart_segment?([{nil, _index} | _rest]), do: true
  defp missing_chart_segment?(_segment), do: false

  defp chart_segment_path([{value, index}], scale) do
    command = chart_point_command(value, index, index, scale)
    command <> " L" <> String.replace_prefix(command, "M", "")
  end

  defp chart_segment_path([{_value, first_index} | _rest] = segment, scale) do
    Enum.map_join(segment, " ", fn {value, index} ->
      chart_point_command(value, index, first_index, scale)
    end)
  end

  defp chart_point_command(value, index, first_index, {minimum, maximum, last_index}) do
    x = 32 + 576 * index / last_index
    y = chart_y(value, minimum, maximum)
    command = if index == first_index, do: "M", else: "L"
    "#{command}#{Float.round(x, 2)},#{Float.round(y, 2)}"
  end

  defp chart_y(_value, minimum, maximum) when minimum == maximum, do: 88.0

  defp chart_y(value, minimum, maximum) do
    span = maximum - minimum
    16 + 144 * (maximum - Decimal.to_float(value)) / span
  end

  defp chart_value(nil), do: "Sin datos"
  defp chart_value(value), do: Decimal.to_string(value, :normal)

  defp chart_scale(points, metric) do
    values = points |> Enum.map(&Map.get(&1, metric)) |> Enum.reject(&is_nil/1)

    case values do
      [] ->
        "No hay valores para graficar."

      values ->
        minimum = Enum.min_by(values, &Decimal.to_float/1)
        maximum = Enum.max_by(values, &Decimal.to_float/1)
        "Escala: #{chart_value(minimum)} a #{chart_value(maximum)} créditos."
    end
  end

  defp first_chart_date([point | _]), do: Date.to_iso8601(point.date)
  defp first_chart_date([]), do: ""
  defp last_chart_date([]), do: ""
  defp last_chart_date(points), do: points |> List.last() |> then(&Date.to_iso8601(&1.date))

  defp daily_cutoff(%{partial: true, cutoff_at: cutoff}),
    do: "Parcial hasta " <> Calendar.strftime(cutoff, "%H:%M UTC")

  defp daily_cutoff(_), do: "Cierre del día UTC"
  defp exact_money(nil), do: "Sin datos"
  defp exact_money(value), do: value |> Decimal.normalize() |> Decimal.to_string(:normal)
  defp timestamp(nil), do: "Sin datos"
  defp timestamp(value), do: Calendar.strftime(value, "%Y-%m-%d %H:%M:%S UTC")
end
