import Config

# Runtime configuration runs after compilation, including on a cold checkout.
config :logger, :default_handler,
  formatter: Logger.Formatter.new(FootballMarket.Observability.JSONFormatter.options())

for {app, values} <-
      Config.Reader.read!(Path.join(__DIR__, "synchronization.exs"),
        env: config_env(),
        target: config_target()
      ) do
  config app, values
end

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/football_market start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :football_market, FootballMarketWeb.Endpoint, server: true
end

trusted_proxies =
  (System.get_env("TRUSTED_PROXY_IPS") || "")
  |> String.split(",", trim: true)
  |> Enum.map(fn address ->
    case address |> String.trim() |> String.to_charlist() |> :inet.parse_strict_address() do
      {:ok, ip} -> ip
      _ -> raise "TRUSTED_PROXY_IPS must contain comma-separated IP addresses"
    end
  end)

config :football_market, :trusted_proxies, trusted_proxies

config :football_market, :quote_mapping_id, System.get_env("QUOTE_MAPPING_ID")

metrics_scrape_token = System.get_env("METRICS_SCRAPE_TOKEN")

config :football_market,
       :metrics_scrape_token,
       if(is_binary(metrics_scrape_token) and metrics_scrape_token != "",
         do: metrics_scrape_token
       )

primary_account_id = System.get_env("MARKET_PRIMARY_ACCOUNT_ID")

config :football_market,
       :initial_issuance_recipients,
       if(is_binary(primary_account_id) and byte_size(primary_account_id) > 0,
         do: [primary_account_id],
         else: []
       )

if config_env() == :dev do
  config :football_market, FootballMarket.Repo,
    log: if(System.get_env("DEV_SQL_LOG") == "1", do: :debug, else: false)

  watchers =
    if System.get_env("DEV_ASSET_WATCHERS") == "0" do
      []
    else
      [
        esbuild: {Esbuild, :install_and_run, [:football_market, ~w(--sourcemap=inline --watch)]},
        tailwind: {Tailwind, :install_and_run, [:football_market, ~w(--watch)]}
      ]
    end

  # Reload browser tabs when matching files change.
  config :football_market, FootballMarketWeb.Endpoint,
    watchers: watchers,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Gettext translations
        ~r"priv/gettext/.*\.po$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/football_market_web/router\.ex$"E,
        ~r"lib/football_market_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  redis_port =
    case Integer.parse(System.get_env("REDIS_PORT") || "6379") do
      {port, ""} when port in 1..65_535 -> port
      _ -> 6379
    end

  config :football_market, :redis,
    host: System.get_env("REDIS_HOST") || "127.0.0.1",
    port: redis_port,
    password: System.get_env("REDIS_PASSWORD")

  jwt_issuer =
    System.get_env("JWT_ISSUER") || raise "JWT issuer configuration is missing"

  jwt_audience =
    System.get_env("JWT_AUDIENCE") || raise "JWT audience configuration is missing"

  jwt_key =
    case System.get_env("JWT_SIGNING_KEY_BASE64") do
      nil ->
        raise "JWT signing key configuration is missing"

      encoded ->
        case Base.decode64(encoded) do
          {:ok, decoded} when byte_size(decoded) >= 32 -> encoded
          _ -> raise "JWT signing key configuration is invalid"
        end
    end

  if jwt_issuer == "" or jwt_audience == "" do
    raise "JWT issuer or audience configuration is invalid"
  end

  config :football_market, FootballMarket.Accounts.Authentication,
    issuer: jwt_issuer,
    audience: jwt_audience,
    signing_key: jwt_key,
    clock: {FootballMarket.Accounts.Authentication, :system_time, []},
    jti_provider: {FootballMarket.Accounts.Authentication, :generate_jti, []},
    clock_skew_seconds: 0

  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :football_market, FootballMarket.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :football_market, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :football_market, FootballMarketWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :football_market, FootballMarketWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :football_market, FootballMarketWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
