# Configuration for "anvil server -config=anvil.hcl". Every attribute is
# optional except catalog.source and the sign-in settings (auth.issuer and
# auth.client_id), which the server refuses to start without. The comment
# after each one is its default and the environment variable that overrides
# it. Relative paths are relative to this file.
# Secrets don't belong here: without a GitHub App, Anvil reads a token from
# ANVIL_GITHUB_TOKEN (development only).

listen   = ":8080"          # ANVIL_LISTEN, or -listen
data_dir = "/var/lib/anvil" # .anvil; ANVIL_DATA_DIR, or -data-dir. Must persist.
workers  = 4                # ANVIL_WORKERS: Terraform applies run at once
# retry_backoff = "1m,4m,16m" # ANVIL_RETRY_BACKOFF: the waits before each retry of an apply that failed for a transient reason. "none" turns retries off

# How long finished operations are kept (docs/server.md#configuration-reference).
# operations {
#   retention = "2160h" # ANVIL_OPERATION_RETENTION: 90 days; "0" keeps them forever
# }

# How long the data of a removed add-on is kept before Anvil deletes it
# (docs/how-it-works.md#kept-data).
# kept_data {
#   retention = "720h" # ANVIL_KEPT_DATA_RETENTION: 30 days. Must be longer than 0
# }

# Serve https with this certificate and key (docs/server.md#serve-over-https).
# Without this block the server serves plain http, so engineers can only sign
# in from the same machine or through a proxy that terminates TLS.
# tls {
#   cert_file = "/secrets/anvil.crt" # ANVIL_TLS_CERT_FILE: PEM, the certificate then any intermediates
#   key_file  = "/secrets/anvil.key" # ANVIL_TLS_KEY_FILE: PEM, a path, not the key
# }

# Serve Prometheus metrics at /metrics on their own listener
# (docs/server.md#metrics): plain http, no sign-in, so choose an address
# only Prometheus can reach. Without this block there are none.
metrics {
  listen = "127.0.0.1:9464" # ANVIL_METRICS_LISTEN
}

# Send OpenTelemetry traces over OTLP/HTTP to Tempo or a collector
# (docs/server.md#traces). Without this block nothing is traced.
# tracing {
#   endpoint = "http://127.0.0.1:4318" # ANVIL_TRACING_ENDPOINT
# }

github {
  organization = "Laratechs" # ANVIL_GITHUB_ORG

  # Repositories that can never become services. Creating or importing one
  # is refused. Each entry is a name or a pattern with * and ?. A list here
  # replaces the default, ["anvil*"], which covers Anvil, its catalog, docs
  # site and templates.
  reserved_repositories = ["anvil*"] # ANVIL_GITHUB_RESERVED_REPOSITORIES, comma-separated

  # Anvil's GitHub identity (docs/github-app.md). Without this block, Anvil
  # acts as ANVIL_GITHUB_TOKEN, else GITHUB_TOKEN, else "gh auth token".
  app {
    id               = "123456"                  # ANVIL_GITHUB_APP_ID: the App's ID or client ID
    private_key_file = "/secrets/github-app.pem" # ANVIL_GITHUB_APP_PRIVATE_KEY_FILE: a path, not the key
    # installation_id = 7890123                  # ANVIL_GITHUB_APP_INSTALLATION_ID: found on the organization if unset
    # client_id       = "Iv1.example"            # ANVIL_GITHUB_APP_CLIENT_ID: the App's client ID (Iv...); imports need it when id is the numeric App ID
  }
}

# How engineers sign in (docs/okta.md). None of it is secret.
auth {
  issuer    = "https://example.okta.com/oauth2/aus1example" # ANVIL_OIDC_ISSUER: the authorization server's issuer URI, not its metadata URL
  client_id = "0oa1example"                                 # ANVIL_OIDC_CLIENT_ID: the CLI's native application
  # audience = "api://anvil"                                # ANVIL_OIDC_AUDIENCE: the audience of the authorization server

  # The issuer's groups that grant Anvil's roles. Everyone signed in may
  # read; developers create and change services; admins also manage
  # bindings, migrate services, cancel retrying operations, save and restore
  # cluster snapshots, and permanently delete services.
  developer_group = "anvil-developers" # ANVIL_AUTH_DEVELOPER_GROUP
  admin_group     = "anvil-admins"     # ANVIL_AUTH_ADMIN_GROUP
}

catalog {
  # Required: a local directory, or git::<url>?ref=<tag or commit>. The
  # server's GitHub identity fetches it, so it may be private.
  source       = "git::https://github.com/Laratechs/anvil-catalog.git?ref=v0.8.0" # ANVIL_CATALOG
  allow_branch = false                                                            # ANVIL_CATALOG_ALLOW_BRANCH: let source name a branch (development only)
}

terraform {
  binary = "terraform" # ANVIL_TERRAFORM_BIN: looked up on PATH unless a path

  state {
    bucket = "anvil-state"    # ANVIL_TF_STATE_BUCKET: GCS bucket; unset keeps state on local disk (development only)
    prefix = "anvil/services" # ANVIL_TF_STATE_PREFIX: each service's state is <prefix>/<name>
  }
}

# Settings for each catalog definition: "service" and "cloud_<provider>".
# What each accepts, and its defaults, is the definition's settings block in
# the catalog ("anvil catalog show"); the server refuses to start if a value
# doesn't fit. The ANVIL_SETTINGS JSON file, if set, wins over a block for
# the same definition, as a whole.

settings "service" {
  registry   = "ghcr.io/laratechs"
  visibility = "private"
}

# How Cloud Run services are deployed. Where they land (the shared project,
# region and Workload Identity provider) is a gcp binding, created once the
# server runs, which is what offers the gcp deployment (docs/gcp-setup.md):
#   anvil binding create -deployment=gcp -set project_id=example-services \
#     -set workload_identity_provider=projects/123456789012/locations/global/workloadIdentityPools/github/providers/laratechs \
#     gcp-shared
settings "cloud_gcp" {
  public = true
}

# DNS names for game-server VMs (docs/gcp-setup.md). With both set, every
# gcpvm service gets an A record <service>.<dns_domain> to its static IP,
# and the server needs CLOUDFLARE_API_TOKEN in its environment. Both
# default to "", which means no records and no token.
# settings "cloud_gcpvm" {
#   dns_zone   = "example.com"      # the Cloudflare zone
#   dns_domain = "apps.example.com"
# }

# AWS accounts have no settings: an aws binding offers them, with where they
# land (anvil binding create -deployment=aws -set email_template=aws+{service}@example.com aws-main).
