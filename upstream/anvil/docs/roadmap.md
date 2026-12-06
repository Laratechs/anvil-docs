# Roadmap to 1.0

What stands between Anvil today and a 1.0 release. This page is a snapshot
taken on 2026-12-06, at v0.3.0 and the changes merged since. The
[issue tracker](https://github.com/Laratechs/anvil/issues) is the source of
truth for each item, and the [changelog](../CHANGELOG.md) records what ships.

## What 1.0 means

Anvil's docs already make one promise about 1.0: it is where breaking stops.
Until then a minor release may break
([Releases and upgrades](releases.md#releases)), and the catalog contract is
provisional ([Versioning and requirements](catalog-contract.md#versioning-and-requirements)).

**1.0 is for one organization: the one that builds Anvil.** Its platform team
runs one server for its own engineers, on GitHub, GCP and Okta. Running
anywhere, for anyone, comes after 1.0, and so does everything that only
another organization would need.

Five gates say what Anvil must do before making the promise. Each closes on
a test, not on a judgment.

| Gate | Closed when |
| --- | --- |
| **1. No ticket for everyday work.** An engineer creates, runs, configures, observes and retires a service without asking the platform team. | Every workflow in [gate 1's list](#gate-1-no-ticket-for-everyday-work) has a passing scenario in the [validation harness](../e2e/README.md), and during the pilot no developer needed an admin for anything on it. |
| **2. The platform team can see and steer a change.** Before a catalog, settings or binding change reaches a service, they can see which services it affects and what it will do, and roll it out. | For each of the three kinds of change, a scenario lists the services affected, previews one and converges them all. |
| **3. The server is safe to depend on.** Its records can be backed up, and a restore on a new machine brings back a working server. | A scenario restores a snapshot onto an empty server, which then applies a change to a service it didn't create. The restore steps are in the server guide. |
| **4. What the docs describe has run for real.** Every documented workflow has run against the real identity provider and cloud, and engineers have used Anvil for real services. | Each item in [gate 4's list](#gate-4-what-the-docs-describe-has-run-for-real) has run, and the pilot has crossed one upgrade. |
| **5. The interfaces are worth keeping.** The catalog contract, HTTP API, CLI, server configuration and stored records are ones Anvil can keep compatible after 1.0. | Every item in [gate 5's list](#gate-5-the-interfaces-are-worth-keeping) is decided, the compatibility policy is published, and an upgrade from the release candidate is tested. |

## Where Anvil is today

Built and released, or merged for the next release:

- **Services:** a repository from a chosen template with a CI workflow the team owns and a
  versioned image; archive, restore and force delete; idempotent requests with
  a recorded operation for each change; and an existing repository brought
  under Anvil with `anvil service import`, after it shows what changes.
- **Deployments:** platform-managed on Cloud Run, ending with a URL serving
  the service's own code, or self-managed in a GCP project of the service's
  own. Bindings say where deployments land, and `anvil service migrate` moves
  a service to a binding's current values.
- **Add-ons:** a PostgreSQL database on a platform-managed deployment.
- **Sign-in and roles:** `anvil login` with Okta, and viewer, developer and
  admin roles from its groups.
- **Catalog:** a separate, versioned catalog behind the
  [catalog contract](catalog-contract.md), with settings, bindings, options
  and add-ons.
- **Verification:** unit and contract tests, the
  [validation harness](../e2e/README.md) against the real binary, Terraform
  and GitHub, and an upgrade scenario from the previous release.

## What a deployment will be

The deployment model changes before 1.0, so that Anvil stays a platform on
top of GCP and GitHub rather than a wrapper over Cloud Run. None of this is
built yet; the [parent issue](https://github.com/Laratechs/anvil/issues/99)
tracks it.

- **A deployment is any running copy of a service's code that Anvil set
  up:** a Cloud Run service today, and later perhaps workloads on GKE, a VM
  running Docker or a Nomad job. Each runtime is a deployment definition in
  the catalog.
- **A service may have several deployments at once,** each on its own
  runtime: an API on Cloud Run and a worker beside it is one service, not
  two.
- **The runtime spec is the team's,** in the runtime's own format (a Cloud
  Run service YAML, Kubernetes manifests, a Nomad jobspec), kept in the
  service's repository and put in place by the team's CI. Anvil doesn't
  translate it, and there is no Anvil-wide workload spec.
- **A service's own cloud is a place deployments land,** as the shared
  project is, not a kind of deployment. Whose account a deployment runs in
  is separate from which runtime runs it.
- **Files in a team's repository are seeded once** and then the team's.
  Only `.github/anvil-ci.env`, Anvil's handoff of deployment variables to
  CI, stays managed.
- **Anvil never rolls out versions.** CI deploys with the runtime's own
  tools.

That draws the line. Anvil owns a service's lifecycle and each deployment's
boundary: its identities and what they may do, its image repository, its
names and where it lands. How the workload runs, and its logs and consoles,
stay with the base platform, where `gcloud`, the console and the runtime's
own docs keep working.

## The gap

Each item's state is one of:

- **Decide**: needs a person, for a decision or for work only a person can do.
- **Ready**: decided, and specified well enough to build.
- **Verify**: built, and the validation harness can't check it, so a person
  runs it against the real thing.
- **Done**: built, merged and tested.

A row with several issues takes the state of the one furthest from done.

### Gate 1: no ticket for everyday work

Today a service reaches "a URL serving my code" unaided. The next steps an
engineer takes still go through the platform team. This list is the whole of
gate 1: a workflow that isn't on it doesn't hold up 1.0.

| Gap | State | Issue |
| --- | --- | --- |
| Memory, CPU, scaling and probes: the team's own Cloud Run spec, which Anvil stops resetting | Ready | [#43](https://github.com/Laratechs/anvil/issues/43) |
| Reading a service's own logs and metrics: developers sign in to the platform's project with Okta | Verify | [#45](https://github.com/Laratechs/anvil/issues/45) |
| Links to a service's console, logs and CI, as a runtime-neutral map each deployment reports, which open once #45 is set up | Decide | [#9](https://github.com/Laratechs/anvil/issues/9), [#101](https://github.com/Laratechs/anvil/issues/101) |
| Lint configuration is seeded once and the team's after creation, as CI already is | Ready | [#79](https://github.com/Laratechs/anvil/issues/79) |
| Removing a deployment without deleting the service, which also lets its type change | Done | [#7](https://github.com/Laratechs/anvil/issues/7) |
| Bringing an existing repository under Anvil: built; import still replaces the repository's own CI and lint files, and will keep them | Ready | [#10](https://github.com/Laratechs/anvil/issues/10) |
| Which runtime comes after Cloud Run, for work such as a scheduled job or a queue worker | Decide | [#80](https://github.com/Laratechs/anvil/issues/80) |

For logs and metrics, the platform team grants the Okta developers group
read access to the platform's project once, at setup
([Developer access](gcp-setup.md#6-developer-access)), so every developer
can read every service there.

One needs the most thought:

- [#80](https://github.com/Laratechs/anvil/issues/80) asks which runtime
  comes after Cloud Run. Today the catalog offers one, a container that
  answers HTTP requests. Whether a service may have more than one deployment
  is decided (yes,
  [#100](https://github.com/Laratechs/anvil/issues/100)), and a new runtime
  is a deployment definition in the catalog, so what remains is which one
  first. Real services decide that: each time a pilot developer needs
  something the catalog doesn't offer, it is recorded on #80.

### Gate 2: the platform team can see and steer a change

All three kinds of change now work this way: `anvil service list` marks a
service whose catalog, settings or binding is outdated, `anvil service plan`
previews what its next apply does, and `anvil service migrate -all`
converges them. The validation harness has a scenario for each kind
(`TestCatalogConverge`, `TestSettingsConverge`, `TestBindingConverge`), and
all three pass, which is the gate's test.

| Gap | State | Issue |
| --- | --- | --- |
| Mark services last applied with an older catalog revision | Done | [#50](https://github.com/Laratechs/anvil/issues/50) |
| Preview what an apply would do: `anvil service plan` | Done | [#47](https://github.com/Laratechs/anvil/issues/47) |
| Settings reach running services at their next apply, and `anvil service migrate -all` converges many services at once | Done | [#46](https://github.com/Laratechs/anvil/issues/46) |
| List a service's operations: `anvil operation list` (on the file store until #68) | Done | [#8](https://github.com/Laratechs/anvil/issues/8) |
| A transient failure is retried three times; `anvil operation cancel` stops it | Done | [#81](https://github.com/Laratechs/anvil/issues/81) |

### Gate 3: the server is safe to depend on

One server holds Anvil's records in files and its leases in memory. The plan
is a store replicated by Raft inside `anvil server`
([#62](https://github.com/Laratechs/anvil/issues/62)), with nothing else to
run.

1.0 needs that store on one node, with snapshot and restore. While the
server is down nobody can change a service, but every service keeps running,
so 1.0 doesn't wait for a second node. The store has to land before the
freeze because 1.0 freezes the stored records. Clustering adds nodes without
changing them, so it [follows 1.0](#after-10).

| Gap | State | Issue |
| --- | --- | --- |
| Foundations: store contract tests, a per-incarnation service ID, progress kept out of the stored record, the state machine | Ready | [#64](https://github.com/Laratechs/anvil/issues/64), [#65](https://github.com/Laratechs/anvil/issues/65), [#66](https://github.com/Laratechs/anvil/issues/66), [#67](https://github.com/Laratechs/anvil/issues/67) |
| A single-node Raft store replaces the file store | Ready | [#68](https://github.com/Laratechs/anvil/issues/68), [#69](https://github.com/Laratechs/anvil/issues/69) |
| A request's records are written in one commit | Ready | [#70](https://github.com/Laratechs/anvil/issues/70) |
| Finished operations age out | Ready | [#71](https://github.com/Laratechs/anvil/issues/71) |
| Snapshot and restore | Ready | [#75](https://github.com/Laratechs/anvil/issues/75) |
| The server's own metrics: Prometheus metrics on a listener of their own, for operations, applies, the worker pool, API requests and calls to GitHub and the identity provider. The store's health joins them with the Raft store | Done | [#82](https://github.com/Laratechs/anvil/issues/82) |
| A review of what the server holds and who can reach it is done: the [security model](security.md). Its findings, most of which change an interface and so land before the freeze: who may import a repository, secrets scoped by name prefix, the CI identity trusting every branch, the role that destroys data, a moved catalog tag, the server's cloud roles, secrets in add-on instance outputs, and the App's installation | Decide | [#83](https://github.com/Laratechs/anvil/issues/83): [#103](https://github.com/Laratechs/anvil/issues/103), [#104](https://github.com/Laratechs/anvil/issues/104), [#105](https://github.com/Laratechs/anvil/issues/105), [#106](https://github.com/Laratechs/anvil/issues/106), [#107](https://github.com/Laratechs/anvil/issues/107), [#108](https://github.com/Laratechs/anvil/issues/108), [#109](https://github.com/Laratechs/anvil/issues/109), [#110](https://github.com/Laratechs/anvil/issues/110) |
| How the pilot's server and CLI are installed: CI attaches the binaries to a private GitHub release for every tag, and the server runs under systemd; no image before 1.0. v0.3.0 is the first release made this way | Done | [#84](https://github.com/Laratechs/anvil/issues/84) |

### Gate 4: what the docs describe has run for real

Sign-in has run against the real Okta. The PostgreSQL add-on is built and
tested against mock providers only. A second engineer has set up the CLI and created a service from the docs
alone ([#85](https://github.com/Laratechs/anvil/issues/85)), but nobody
else has used Anvil for real work yet. Self-managed GCP projects are no
longer verified here: they are being redesigned as a service's own cloud, in
[gate 5](#gate-5-the-interfaces-are-worth-keeping).

| Gap | State | Issue |
| --- | --- | --- |
| Sign-in and roles against a real Okta authorization server | Done | [#52](https://github.com/Laratechs/anvil/issues/52) |
| The PostgreSQL add-on on real Cloud SQL, including detaching while connections are open | Verify | [#42](https://github.com/Laratechs/anvil/issues/42) |
| The pilot | Decide | [#86](https://github.com/Laratechs/anvil/issues/86) |

**The pilot** is two developers, the maintainer and one other, running real
services. They use Anvil together on shared services and each alone on their
own, and stay on it across at least one upgrade. Whenever one of them has to
ask an admin, leave Anvil or work around it, that becomes an issue. Those
issues settle the Decide items in gate 1.

### Gate 5: the interfaces are worth keeping

Whatever ships in 1.0 stays. These are what would be frozen by accident.
The first four rows are the deployment model
([above](#what-a-deployment-will-be)), under one
[parent issue](https://github.com/Laratechs/anvil/issues/99).

| Gap | State | Issue |
| --- | --- | --- |
| Names from before deployments: `spec.clouds`, `cloud_<name>` and a binding's `provider` still say cloud ([Glossary](../CONTEXT.md#names-from-before-deployments)). Decided: rename them to deployment, before a service can have several | Ready | [#87](https://github.com/Laratechs/anvil/issues/87) |
| A service can have several deployments. Decided yes; the record holds a list and the engine allows one. Open: how deployments are named and how the CLI shows several | Decide | [#100](https://github.com/Laratechs/anvil/issues/100) |
| The engine and CLI stop assuming an HTTP container on Cloud Run: runtime-neutral status keys instead of `url`, `public` and `console_url`, and the ghcr.io image status retired | Decide | [#101](https://github.com/Laratechs/anvil/issues/101), [#98](https://github.com/Laratechs/anvil/issues/98) |
| A service's own cloud is a place its deployments land, not a kind of deployment. Open: the word for where a deployment lands, and the commands | Decide | [#41](https://github.com/Laratechs/anvil/issues/41) |
| MVP leftovers in the API: the deprecated top-level `description` and `error`, and `?wait=true` ([Compatibility notes](api.md#compatibility-notes)) | Ready | [#88](https://github.com/Laratechs/anvil/issues/88) |
| Catalog contract 2 is still read, and the contract that 1.0 freezes isn't chosen | Decide | [#89](https://github.com/Laratechs/anvil/issues/89) |
| Upgrade code for releases nobody runs: settings that moved to bindings, deployments from before bindings, services created with a team ([Older releases](releases.md#older-releases)) | Ready | [#90](https://github.com/Laratechs/anvil/issues/90) |
| A compatibility policy for after 1.0: what may change in the API, CLI, configuration and stored records, how deprecations are announced, and which upgrade paths are tested | Decide | [#91](https://github.com/Laratechs/anvil/issues/91) |
| Sender-constrained tokens (DPoP): deferred, because a key beside the token adds little over a five-minute access token and `Bearer` can later accept `DPoP` beside it | Done | [#57](https://github.com/Laratechs/anvil/issues/57) |
| Machine callers: only people can sign in, so CI can't call Anvil | Decide | [#92](https://github.com/Laratechs/anvil/issues/92) |

## A suggested order

The gates don't have to close in order, and the store work depends on
nothing else here. The pilot starts early, because it is what settles the
open decisions.

1. **Prove what's built.** Run the PostgreSQL add-on for real, as sign-in
   already has, and correct the guides. This is checking, not building, and everything
   after it stands on these features.
2. **Unblock the pilot.** Secrets (#6, verified), import (#10) for the services that
   already exist, and team-owned CI (#77, verified).
3. **Start the pilot** on the current server, with the team's own Cloud Run
   spec (#43) and lint configuration (#79). Record what it turns up against
   logs (#45), links (#9) and the runtime after Cloud Run (#80).
4. **Remove the remaining tickets,** in the order the pilot asks for them.
   Undeploy (#7) is done.
5. **Show what a change will do.** The catalog marker (#50), plan (#47),
   settings and convergence (#46), the operation list (#8) and retries (#81)
   are done.
6. **Replace the store.** Foundations, the single-node switch, then snapshot
   and restore (#64 to #71, #75). The operation list (#8) moves onto it. This
   can run alongside steps 2 to 5, and the pilot crosses it as an upgrade.
7. **Change the deployment model.** The rename (#87) first, then several
   deployments per service (#100), the runtime-neutral engine and CLI (#101)
   and a service's own cloud as a place (#41). Each changes the stored
   record or the catalog contract, so all of them land before the freeze.
8. **Freeze.** Remove the leftovers, write the compatibility policy, and tag
   a release candidate. The names are settled (#87).

## After 1.0

Decided and deliberately later. None of it changes an interface 1.0 freezes.

- **Clustering:** peer TLS, join and remove, leader-only work, status and
  readiness ([#72](https://github.com/Laratechs/anvil/issues/72),
  [#73](https://github.com/Laratechs/anvil/issues/73),
  [#74](https://github.com/Laratechs/anvil/issues/74),
  [#76](https://github.com/Laratechs/anvil/issues/76)). Until then a lost
  node is restored from a snapshot.
- **Running anywhere.** Terraform state in S3-compatible storage as well as
  GCS ([#63](https://github.com/Laratechs/anvil/issues/63)), and public
  binaries and a container image for other organizations.
- **Sender-constrained tokens (DPoP).** Worth building once the key can live
  somewhere the token doesn't (the keychain or a hardware key) or machine
  callers arrive ([#57](https://github.com/Laratechs/anvil/issues/57)). Until
  then the Okta access policy keeps the access token to five minutes.

## Out of scope for 1.0

Each is a documented limitation today
([Known limitations](decisions.md#known-limitations)). Saying so here keeps
them from becoming silent gaps; any can be pulled in.

- **AWS.** Anvil offers neither a deployment nor a cloud on AWS.
- **Services outside GitHub,** and CI other than GitHub Actions
  ([#33](https://github.com/Laratechs/anvil/issues/33)).
- **Credentials per binding.** One server holds one identity per provider
  ([#33](https://github.com/Laratechs/anvil/issues/33)).
- **A portal** or another request interface on top of the API.
- **Identity providers other than Okta.**
- **Credentials in the operating system's keychain.**
- **Branch protection** on service repositories.
- **Platform CI changes for existing services.** The CI workflow arrives
  with the template and is the team's from then on, so a later improvement
  reaches new services only
  ([#78](https://github.com/Laratechs/anvil/issues/78)).
