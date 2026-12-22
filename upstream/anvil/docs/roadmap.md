# Roadmap

What Anvil does next, and why. This page is a snapshot taken on 2026-12-18.
The plan is a short list of real services to run on Anvil, in order. Work is
tracked in a private issue tracker, which the numbers below refer to, and the
[changelog](../CHANGELOG.md) records what ships.

## The plan is real services

Until December 2026 the plan was a checklist of what Anvil must do before
1.0. With no service running on Anvil, that list never ran out: every item
answered "what would we regret freezing?", and that question always has one
more small answer. So the plan now starts from the other end.

**Work is planned only when a named, real service is blocked on it.** That
rule admits new work, and it is the whole plan: the steps below say which
services, in which order.

1. **Service 1: bring one existing service under Anvil and run it.** An
   existing Go bot, with its own history and no CI, is imported and deployed
   on Cloud Run. Done when it has run from Anvil for two weeks with no
   workaround: nobody asked an admin, left Anvil or patched around it.
2. **Service 2: create a new service that needs a database.** This runs the
   PostgreSQL add-on on real Cloud SQL, which is the only way that add-on gets
   verified.
3. **Service 3: one that doesn't fit Cloud Run.** Something that isn't a
   container answering HTTP requests. What it runs into decides which runtime
   comes after Cloud Run, with evidence instead of a guess.
4. **Cross one upgrade with those services on it,** with the upgrade
   scenario in the [validation harness](../e2e/README.md) running again.
5. **Then ask the 1.0 question:** which of the interfaces these services
   used are worth keeping?

"Two weeks" and "three services" are the maintainer's to set.

**Breaking changes get harder when Service 1 runs.** Until then Anvil has no
users, and a release may break freely. From that day a breaking change needs
an upgrade path, and today the upgrade scenario is skipped: the last release
predates the embedded store, and nothing migrates its records
([Older releases](releases.md#records-moved-into-an-embedded-store)). Step 4
is where that gets paid for.

## What 1.0 means

Anvil's docs make one promise about 1.0: it is where breaking stops. Until
then a minor release may break
([Releases and upgrades](releases.md#releases)), and the catalog contract is
provisional
([Versioning and requirements](catalog-contract.md#versioning-and-requirements)).

**1.0 is for one organization: the one that builds Anvil.** Its platform team
runs one server for its own engineers, on GitHub, GCP and Okta. Running
anywhere, for anyone, comes after 1.0.

1.0 has no date and no checklist. It is tagged after step 5, from what the
services showed.

## Where Anvil is today

Built and released, or merged for the next release:

- **Services:** a repository from a chosen template with a CI workflow the
  team owns and a versioned image; archive, restore and force delete;
  idempotent requests with a recorded operation for each change; and an
  existing repository brought under Anvil with `anvil service import`, after
  it shows what changes.
- **Deployments:** platform-managed on Cloud Run, ending with a URL serving
  the service's own code, or self-managed in a GCP project of the service's
  own. Bindings say where deployments land. Runtime secrets are read by the
  service's own identity and never pass through Anvil. `anvil service
  undeploy` removes a deployment and keeps the service.
- **Add-ons:** a PostgreSQL database on a platform-managed deployment, tested
  against mock providers only.
- **Steering a change:** `anvil service list` marks a service whose catalog,
  settings or binding is outdated, `anvil service plan` previews its next
  apply, and `anvil service migrate -all` converges them. `anvil operation
  list` shows what changed and who asked, and a transient failure is retried.
- **Sign-in and roles:** `anvil login` with Okta, and viewer, developer and
  admin roles from its groups.
- **The server:** records in an embedded Raft store on one node, with
  snapshot and restore; Prometheus metrics and OpenTelemetry traces; release
  binaries for every tag, with the server under systemd. Its
  [security model](security.md) says what it holds and who can reach it.
- **Catalog:** a separate, versioned catalog behind the
  [catalog contract](catalog-contract.md), with settings, bindings, options
  and add-ons. A catalog tag that moves stops the server.
- **Verification:** unit and contract tests, and the
  [validation harness](../e2e/README.md) against the real binary, Terraform
  and GitHub.

## What the services are blocked on

Everything open in the tracker is in this table. Each item's state is one of:

- **Decide**: needs a person, for a decision or for work only a person can do.
- **Ready**: decided, and specified well enough to build.
- **Verify**: built, and the validation harness can't check it, so a person
  runs it against the real thing.
- **Done**: built, merged and tested.

A row with several issues takes the state of the one furthest from done.

| Gap | State | Issue |
| --- | --- | --- |
| Service 1 itself: choose the service, import it, and run it for two weeks | Decide | #86 |
| Service 1: who may import a repository. Its GitHub admins, proven by signing in to GitHub from the CLI. Built; a person still has to try it against the real App | Verify | #103 |
| Service 1: import adds only the files the repository lacks, and CI only when it has none | Done | #120 |
| Service 1: lint configuration is seeded once and the team's after that, as CI already is. Released in catalog v0.7.0 | Done | #79 |
| Service 1: import's preview and docs say that rule, with a scenario for a repository that keeps its own CI. Built. A person still has to run the scenario's import steps, which need a GitHub sign-in | Verify | #10, #121 |
| Service 1: memory, CPU, scaling and probes are the team's own Cloud Run spec, which Anvil stops resetting. A bot that holds a connection open needs an instance that stays up. Built for the `go`, `python`, `rust` and `typescript` templates. Only the `go` one was tried on real Cloud Run | Done | #43 |
| Service 1: reading a service's own logs and metrics, by signing in to the platform's project with Okta | Verify | #45 |
| Service 2: the PostgreSQL add-on on real Cloud SQL, including detaching while connections are open | Verify | #42 |
| Service 2: detaching an add-on keeps its data for 30 days instead of dropping the database, so one developer can't destroy another service's data. Built; it still has to be tried on real Cloud SQL. Deleting the data sooner, with an admin's approval, is not built | Ready | #106 |
| Service 3, as a candidate: a Vintage Story server on a VM. The template is built. Its GitHub repository has to be created, and a player has to join a real server | Decide | #127 |

For logs and metrics, the platform team grants the Okta developers group
read access to the platform's project once, at setup
([Developer access](gcp-setup.md#6-developer-access)), so every developer
can read every service there.

## Deferred until a service needs it

In December 2026 everything no service was blocked on was closed in the
tracker, under the label `pre-reset`. Nothing there was judged wrong. Each
comes back when a service runs into it, with that service named:

- **The deployment model:** runtimes other than Cloud Run, several
  deployments for one service, a service's own cloud as a place deployments
  land, and renaming cloud to deployment in records and the API. The
  decisions already made are in
  [Decisions and known limitations](decisions.md). Service 3 is expected to
  bring the first of these back.
- **The freeze:** the catalog contract 1.0 keeps, the compatibility policy,
  and removing upgrade code for releases nobody runs.
- **Machine callers:** letting CI and other programs call Anvil.
- **Security findings whose fix is deferred:** secrets scoped by name prefix,
  the CI identity trusting every branch, the server's project-wide cloud
  roles, and the GitHub App's installation on every repository. Each stays
  recorded under [Known limitations](security.md#known-limitations) in the
  security model. Deferring the fix doesn't accept the risk.
- **Clustering:** more than one server node. Until then a lost node is
  restored from a snapshot.
- **Further out:** Terraform state in S3-compatible storage, company DNS
  names for deployments, and game servers that start and stop.

## Out of scope

Each is a documented limitation today
([Known limitations](decisions.md#known-limitations)). Saying so here keeps
them from becoming silent gaps; any can be pulled in by a service that needs
it.

- **AWS.** Anvil offers neither a deployment nor a cloud on AWS.
- **Services outside GitHub,** and CI other than GitHub Actions.
- **Credentials per binding.** One server holds one identity per provider.
- **A portal** or another request interface on top of the API.
- **Identity providers other than Okta.**
- **Credentials in the operating system's keychain.**
- **Branch protection** on service repositories.
- **Platform CI changes for existing services.** The CI workflow arrives
  with the template and is the team's from then on, so a later improvement
  reaches new services only.
