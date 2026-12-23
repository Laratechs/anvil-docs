# Decisions and known limitations

The choices that shape what Anvil does today, and what it doesn't do yet.
Anvil is before 1.0, so some of these will change; the
[changelog](../CHANGELOG.md) records each change. The
[roadmap](roadmap.md) says what comes next.

## Principles

Anvil sits on top of GCP and GitHub. These rules keep it a platform on top
of them rather than a wrapper around them.

- **Anvil abstracts what only it owns:** that a service exists and its
  lifecycle, each deployment's boundary (its identities, what they may do,
  its image repository and its names), where deployments land, and shared
  add-ons. Nothing underneath models these for Anvil.
- **Anvil passes through what the base platform already models well.**
  Developers read logs in the GCP console, not through Anvil. The catalog is
  plain Terraform, and a PostgreSQL tenant is plain PostgreSQL.
- **Guardrails configure the base platform before Anvil refuses a
  request.** A boundary is held by IAM or organization policy where it can
  be: `ci-<service>` can act only as `run-<service>`, so CI can't deploy
  with another service's identity, whatever it asks for.
- **Every refusal names its reason** and what to do instead.
- **Anvil floats.** When GCP or GitHub ship something Anvil does, or nothing
  consumes what Anvil does, Anvil retires its own version. The templates
  stopped publishing images to ghcr.io once nothing pulled them from there.

## Decisions

- **Requests describe desired state.** Every request says what you want, not
  what to do, so repeating one is always safe
  ([How Anvil works](how-it-works.md#idempotency)).
- **Terraform provisions everything.** Each service is its own Terraform root
  module with its own state, so every repository setting, file and cloud
  resource is tracked and can be re-applied.
- **The engine and the catalog are separate.** Anvil doesn't know what a
  service or a deployment is made of. A catalog does, and the
  [catalog contract](catalog-contract.md) is the only interface between them.
- **Request interface:** the CLI and the HTTP API. A portal or a GitHub issue
  form can sit on top of the API later.
- **Ownership:** services have no owning team; they belong to the
  organization. Any developer may create, change, archive or restore any
  service.
- **Roles:** viewer, developer and admin, organization-wide, from two groups
  at the identity provider. Anvil declares what each may do; the catalog
  doesn't. Everyone signed in may read. Admins, meant to be the platform
  team, are the only ones who manage bindings, migrate services and
  permanently delete them. There are no per-service or per-team
  permissions. A change of groups takes effect at the next token, within the
  access token's lifetime.
- **Deleting data for good:** takes the admin role. Anvil decides this before
  anything runs, from the action and what the catalog declares `stateful`. A
  developer isn't just refused: Anvil stores [an approval
  request](how-it-works.md#deleting-data-takes-an-admin), and an admin's
  approval runs exactly what was asked for. Everything a developer can undo
  stays free of approval.
- **Identity:** engineers sign in with the organization's identity provider
  (Okta), and Anvil accepts only access tokens minted for it. It never
  receives a credential that works anywhere else, such as a GitHub token,
  holds no sign-in secret and keeps no sessions. A token works until it
  expires (an hour by default), so removing someone's access takes effect
  then. Only people sign in: there are no machine callers yet. The CLI keeps
  its credentials in a file only the user can read, not in the operating
  system's keychain, and the access token is a bearer token: a copy works
  until it expires, so the Okta access policy should keep that short (five
  minutes). Tokens aren't bound to a key (DPoP): the key would sit beside
  the token, so it wouldn't stop a copy taken from the engineer's disk.
- **Seeing a service:** the platform team grants the Okta developers group read
  (`roles/run.viewer`, logging and monitoring viewer) on the shared project
  once, through Workforce Identity Federation, so developers sign in to the
  console with the same Okta sign-in as Anvil
  ([Developer access](gcp-setup.md#6-developer-access)). Anvil itself
  grants no access to people. Read is organization-wide, as services have no
  owner. Anvil doesn't proxy logs.
- **Naming:** 3–25 characters, lowercase letters, digits and single hyphens,
  starting with a letter. A few generic names are reserved.
- **CI and registry:** GitHub Actions. A service's image is published only
  to its own deployment's image repository, which Anvil removes with the
  deployment; a service without a deployment publishes nothing. There is no
  shared registry: nothing pulled from one, and nothing could delete its
  packages ([Publish only what something consumes](authoring.md#publish-only-what-something-consumes)).
  Images are tagged `0.1.<run>` and `sha-<commit>`, and carry a BuildKit
  SBOM and provenance record. Signed GitHub artifact attestations are left
  out because private repositories need GitHub Enterprise Cloud for them.
- **Boilerplate updates:** app code, the CI workflow and the lint
  configuration are seeded once, and are the team's after creation. Anvil never
  overwrites them, so a change to a template reaches new services only. The one
  file Anvil keeps up to date is `.github/anvil-ci.env`.
- **Where services run:** optional, and a service has one deployment whose type
  can't change while it is deployed: `anvil service undeploy` removes it,
  and the service can then get either type.
  - **Platform-managed** (the default): a Cloud Run service per service, in one
    shared GCP project the platform team runs. Anvil provisions the slot and the
    identities. The service's CI pushes to its own Artifact Registry repository
    and deploys, authenticated by GitHub OIDC with no stored keys.
  - **Self-managed:** a cloud of the service's own, such as an empty GCP
    project. A project per service is offered only this way: scaffolding one for
    every service was far more than the workflow needs.
  - Anvil starts a platform service's first CI run by committing CI's settings,
    and the CLI waits for it, so `anvil service create -deploy` ends with a URL
    serving the new repository's code.
- **Add-ons:** extra infrastructure on a platform-managed deployment, the first
  being a PostgreSQL database
  ([The postgres add-on](gcp-setup.md#the-postgres-add-on)).
  - One instance per binding is shared, and each service gets a tenant of its
    own: a database and a role only its runtime identity can use, with no
    password.
  - The instance has a record and a Terraform state of its own; each tenant
    stays in its service's state. Anvil creates the instance with the first
    tenant and deletes it with the last tenant or kept data, counting them from
    service records rather than storing a count.
  - Archiving a service with an add-on is refused, since a restore couldn't
    bring the data back. Deleting the service deletes the tenant and says so.
  - Removing an add-on, or undeploying, [keeps its
    data](how-it-works.md#kept-data) for 30 days. Services have no owner, so any
    developer can remove any service's add-on. That is safe because any
    developer can also undo it, so nobody has to approve it. Deleting the kept
    data before its date can't be undone, so that takes an admin.
  - Kept data has a Terraform state of its own. If it stayed in the service's
    state, every apply of the service would have to avoid destroying it.
  - Self-managed services build their own.

## Known limitations

### Using Anvil

- **Read access is organization-wide.** Every developer can read every
  platform-managed service, logs included, once the platform team has set up
  [developer access](gcp-setup.md#6-developer-access). Anvil doesn't manage
  it, and has no logs command.
- **A deployment's type is fixed.** A service can't move between the platform
  and a cloud of its own.
- **A service with its own cloud can't be archived.** An archive tears a
  deployment down, and restoring couldn't bring back what the team built in a
  project of its own, so `anvil service archive` refuses it. Only
  `anvil service delete` deletes the project, with everything in it, after a
  warning that says so. An AWS account is never deleted by Anvil.
- **Cloud Run.** Services are public (anyone with the URL can call them) unless
  they choose `-option public=false` or the operator sets `cloud_gcp.public` to
  `false`. Their runtime account reads only secrets named `<service>-*`,
  whose values never pass through Anvil. The team decides how its service
  runs, in a Cloud Run service YAML that its CI deploys. Anvil manages only
  that the service exists, its name, runtime identity, ingress and labels,
  and whether it is public. See
  [Running services on Cloud Run](gcp.md#known-limitations) and
  [Cloud Run setup](gcp-setup.md#known-limitations).
- **No branch protection.** Service repositories get no branch protection or
  required code owner review, which GitHub offers private repositories only on
  paid plans, so a pull request can be merged with failing CI. A catalog for an
  organization on such a plan can add it to its repository component.
- **Commit noise.** The GitHub provider writes one commit per file, so a new
  repository starts with about 10 small commits and applies run with
  `-parallelism=1`. One of them, `.github/anvil-ci.env`, is there on purpose:
  Anvil commits it whenever it changes CI's Actions variables, so CI runs with
  them.
- **Services from older releases.** Services created before teams were
  removed, or while services were private by default, change on their next
  apply; see [Older releases](releases.md#older-releases).

### Running Anvil

- **Single instance.** Records live in an embedded Raft store in the data
  directory, and leases are held in memory, so run one `anvil server` with the
  data directory on a persistent volume. Terraform's state lock still guards
  against two servers applying at once. Clustering, with separate API and
  worker roles, would remove this limit. It is planned for after 1.0.
- **Only transient failures are retried.** Anvil retries an apply that failed
  for a reason it can tell is temporary: a rate limit (HTTP 429), a GitHub or
  GCP server error (5xx), a network timeout or reset, or a DNS failure. It
  makes up to three retries, after 1, 4 and 16 minutes, so four attempts in
  all, and the operation records each one. Every other failure (a rejected
  argument, a missing permission, a failed validation) and a transient one
  that is still failing after the last retry stops, and waits for someone to
  repeat the request. An admin can stop the retries with `anvil operation
  cancel`. The list of transient errors is matched against Terraform's
  message, so an error it doesn't know is not retried. Add-on instances
  aren't retried: they wait for a request as before.
- **ghcr.io images outlive deleted services.** The templates no longer
  publish to ghcr.io, but a service created before that change (its CI is
  its team's) or a catalog whose template still does leaves a package
  behind. The GitHub App can't delete it, and Anvil deliberately holds no
  other token that could. Until someone deletes it by hand (the delete's
  warning has the command), a new service with the same name can't publish
  there.
- **Anvil reaches add-on instances over the network.** A tenant's database and
  role are created over a SQL connection from the Anvil server, because the
  provider's API alone can't keep one tenant out of another's database. The
  server needs network access to each instance.
- **Add-on instances aren't migrated.** An instance keeps the binding revision
  it was created with until its last tenant and kept data are gone. Nothing
  moves it to a newer one.
- **Undeploying destroys the deployment's own data.** Only the data in its
  add-ons is kept, so undeploying a deployment that holds data takes an admin.
- **Approval requests notify nobody.** Admins find them with `anvil approval
  list`, so a developer in a hurry has to tell one.
- **Deleting a service has no approval request.** A developer who asks for
  one is refused and has to ask an admin to run it.
- **AWS is off.** The catalog keeps its AWS account definition, but Anvil
  offers it only while an aws binding exists, and none should be created until
  AWS is taken up again.

### Building a catalog

- **Catalog contract 2 is still read.** Contract 3 adds add-ons, and
  contract 2 will stop being read in a later release, so move catalogs to
  contract 3. The contract's own limits are in
  [the catalog contract](catalog-contract.md#known-limitations).
