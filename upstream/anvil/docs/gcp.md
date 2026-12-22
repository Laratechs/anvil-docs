# Running services on Cloud Run

Anvil's platform-managed deployment gives a service a place to run: a
**Cloud Run service in one shared project** that the platform team sets
up once
([Cloud Run setup](gcp-setup.md)). Anvil creates
the service's slot and identities; the service's own CI pushes images and
deploys. Anvil never rolls out versions.

```
anvil service create -deploy orders     # or, for an existing service: anvil service deploy orders
```

For each service, in the shared project and region, Anvil creates:

| Resource | Name | Purpose |
| --- | --- | --- |
| Cloud Run service | `orders` | Runs the service. Serves a placeholder until CI's first deploy. Public unless the service chooses `-option public=false` ([Public or private](#public-or-private)) |
| Artifact Registry repository | `orders` | The service's images, `REGION-docker.pkg.dev/PROJECT/orders/orders` |
| Service account | `run-orders` | What the service runs as. It can read the Secret Manager secrets named `orders-*` in the shared project ([Runtime configuration](#runtime-configuration)), and has no other roles |
| Service account | `ci-orders` | What CI deploys as. Only workflows in `Laratechs/orders` can use it, and it can only push to `orders`'s image repository, deploy the `orders` Cloud Run service, and run it as `run-orders` |

It sets these Actions variables on the service's repository, which the
template's `deploy` job uses: `ANVIL_GCP_PROJECT`, `ANVIL_GCP_REGION`,
`ANVIL_GCP_SERVICE`, `ANVIL_GCP_IMAGE`, `ANVIL_GCP_SERVICE_ACCOUNT` and
`ANVIL_GCP_WORKLOAD_IDENTITY_PROVIDER`. Then it commits
`.github/anvil-ci.env`, a copy of those variables, which starts CI: the
run builds the repository's code and deploys it. The CLI follows that run
on GitHub (with your own GitHub token, from `gh auth token`, which never goes
to Anvil) and ends with the URL:

```
$ anvil service create -deploy orders
Provisioning orders.

  ✓ Request accepted (operation op_...)
  ✓ Applied (repository, boilerplate, Cloud Run service)
  ✓ Ready in 48s
  ✓ CI started: https://github.com/Laratechs/orders/actions/runs/...
  ✓ Deployed by CI in 3m12s

Service:     orders (ready)
...
Open:  https://orders-....a.run.app
```

`-wait-deploy=false` returns once Anvil is done, leaving CI to deploy on
its own.

`anvil service delete -force` destroys all of this, images included.
`anvil service delete` (archive) destroys it too, to save cost, but keeps
the service in Anvil; restoring it (`anvil service create`) recreates it.

## Public or private

Services are public by default: anyone with a service's URL can call it,
so it opens in a browser. Each service chooses with its `public` option:

```
anvil service create -deploy -option public=false orders   # private from the start
anvil service deploy -option public=false orders           # make an existing one private
anvil service deploy -option public=null orders            # back to the default
```

A private service needs an identity token to call (`gcloud run services
proxy orders --region=REGION`, or `curl -H "Authorization: Bearer
$(gcloud auth print-identity-token)"`) from a principal with
`roles/run.invoker`.

Services that don't choose follow the platform team's default
([Cloud Run setup](gcp-setup.md#public-or-private-services)).

## How CI deploys

The template's CI (`.github/workflows/ci.yml` in
`Laratechs/anvil-template-go`, copied into a service when it is created and
the team's after that) has two jobs that
run on pushes to `main`. `push` runs when `ANVIL_GCP_IMAGE` is set: it
exchanges the workflow's GitHub OIDC token for the `ci-<service>`
identity and pushes the image to `ANVIL_GCP_IMAGE`. `deploy` needs it and
runs when `ANVIL_GCP_SERVICE` is set: it adds that image's digest to the
repository's `service.yaml` ([Runtime
configuration](#runtime-configuration)), applies the result with `gcloud run
services replace`, and puts the URL in the run's summary. A service
with a project of its own gets `push` only
([Self-managed projects](gcp-setup.md#self-managed-projects)). The image
is built once, by the `build` job, and kept as a run artifact: `push`
copies it, with its SBOM and provenance, to the service's own Artifact
Registry repository, and `deploy` runs its linux/amd64 image by digest.
That repository is the only place CI publishes the image, and it goes
with the deployment. A service without a deployment publishes nothing:
its build is the check
([Publish only what something consumes](authoring.md#publish-only-what-something-consumes)).

Variables alone don't start CI, so Anvil's `github-repository` component
commits `.github/anvil-ci.env` after setting them (and after the files it
keeps in sync with the template). That push runs CI with the new variables, both for a new
service and when a cloud is added to an existing one. Its SHA is the
service's `ci_commit` status, which the CLI follows.

## Runtime configuration

The team decides how its service runs on Cloud Run, in a `service.yaml` file
in the service's repository. The file is a standard [Cloud Run service
YAML](https://docs.cloud.google.com/run/docs/reference/yaml/v1), and the
`deploy` job applies it on every deploy. An Anvil apply leaves those settings
alone, with [one exception](#known-limitations).

| Managed by | Settings |
| --- | --- |
| The team, in `service.yaml` | Memory and CPU, minimum and maximum instances, concurrency, timeout, probes, environment variables, secrets, volumes, sidecars, networking, and any other setting Cloud Run offers |
| Anvil | The service's existence and name, the service account it runs as (`run-orders`), whether it is [public or private](#public-or-private), its ingress, and the `managed-by` and `anvil-service` labels |

To change a setting, copy its YAML from Google's documentation into
`service.yaml` and merge. For example, these lines give `orders` 1 GiB of
memory, an environment variable and a secret:

```yaml
spec:
  template:
    spec:
      containers:
        - image: IMAGE # CI replaces IMAGE with the image it built
          resources:
            limits:
              memory: 1Gi
          env:
            - name: LOG_LEVEL
              value: debug
            - name: DB_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: orders-db-password # the secret's name
                  key: latest # the secret's version
```

The template's README has a complete file, which also keeps one instance
always running.

Each deploy replaces the service's whole configuration. A setting you remove
from `service.yaml` goes back to Cloud Run's default, and a change made with
`gcloud` lasts only until the next deploy. The `deploy` job keeps the settings
Anvil manages by copying them from the running service, so leave them out of
the file. If you write your own workflow with `gcloud run services replace`,
copy them the same way.

### Secrets

Secrets live in Secret Manager in the shared project, never in the
repository. A secret's name must start with the service's name and a
hyphen, such as `orders-db-password` for `orders`. `run-orders` can read those
secrets and no others. A deploy that refers to a missing secret, or to one with
another name, fails, and the earlier revision keeps serving.

Writing a secret is the team's own step, with `gcloud`, so a value never
passes through Anvil or the repository:

```
printf %s "$VALUE" | gcloud secrets create orders-db-password \
  --project=PROJECT --data-file=-
printf %s "$NEW_VALUE" | gcloud secrets versions add orders-db-password --data-file=-   # rotate
```

Creating and adding versions needs access to the shared project's Secret
Manager, which is granted outside Anvil. A `latest` reference picks up a
new version on the next deploy; pin a number to control when it changes.

### Services without a service.yaml

A service created before its template had a `service.yaml` keeps its Cloud Run
settings in three places:

- `.github/runtime-env.yaml` holds environment variables, as `KEY: value`
  lines.
- `.github/runtime-secrets.txt` maps environment variables to secrets, as
  `ENV_VAR=secret-name:version` lines.
- Flags on the `gcloud run deploy` command in `.github/workflows/ci.yml` set
  everything else, such as `--memory=1Gi`.

Anvil leaves these settings alone too. To move a service to `service.yaml`:

1. Copy `service.yaml` and the `deploy` job in `.github/workflows/ci.yml` from
   the service's template, such as `Laratechs/anvil-template-go`.
2. Add the service's settings to `service.yaml`.
3. Delete the two `.github/runtime-*` files.

## Seeing a service

Developers read their service in the shared project's console: logs,
metrics, revisions and the Cloud Run service's settings. The platform team
grants that once to the Okta developers group, and Anvil grants nothing to
people ([Developer access](gcp-setup.md#6-developer-access)). Developers
sign in at the link the platform team gives them, with the same Okta account
as `anvil login`.

Read is organization-wide: every developer can read every platform-managed
service, logs included. It is read only: changing a service is a CI
deploy, and going back is [Rolling back](#rolling-back). A service with a project of its own is
managed by its team, who set their own access.

## Rolling back

Each run's `deploy` job deploys the image that run built, by digest. To
put an earlier version back, re-run the `deploy` job of the run that
deployed it: on the run's page in GitHub, open the `deploy` job and
choose **Re-run this job**, or

```
gh run list --repo Laratechs/orders --branch main      # find the run that deployed the good version
gh run view RUN_ID --repo Laratechs/orders             # its jobs, with their IDs
gh run rerun RUN_ID --repo Laratechs/orders --job JOB_ID   # re-run its deploy job
```

The re-run applies the `service.yaml` of the commit it ran for, so settings
go back with the image.

The re-run reuses the earlier run's build, so nothing is rebuilt, and it
deploys with the same `ci-<service>` identity, so it needs no access to
the shared project. Nothing pins the old version: the next push to
`main` deploys again, so revert the bad commit too. GitHub re-runs jobs
for 30 days after a run, and the image must still be in the service's
Artifact Registry repository.

## Known limitations

- **Granting callers is by hand.** A private service needs an identity
  token to call, and Anvil grants `roles/run.invoker` to no one.
- **Following CI needs read access.** The CLI reads the repository's
  Actions runs with your GitHub token. If it can't (or Actions is
  disabled), the command fails after Anvil's change succeeded; CI still
  deploys on its own. Use `-wait-deploy=false` to skip the wait.
- **Making a service public or private can reset some team settings.** To
  change a setting Anvil manages, Terraform sends Cloud Run the whole
  service, without any setting its Google provider (6.x) doesn't support.
  One of those is the service-level maximum number of instances,
  `run.googleapis.com/maxScale`. Re-run the latest `deploy` job to restore
  it, or use the revision-level `autoscaling.knative.dev/maxScale`, which
  the provider supports.
- **CI can change the ingress and Anvil's labels.** The template's `deploy`
  job keeps them, but a team can change its workflow, and `ci-<service>` can
  update the Cloud Run service. The next apply that Anvil runs for the
  service restores them. Making a service public or private needs a
  permission that `ci-<service>` doesn't have.
- **Secret names are the boundary.** `run-<service>` reads every secret
  named `<service>-*`, so a service whose name is the start of another's
  (`orders` and `orders-eu`) can read that service's secrets. Avoid such
  names, or name secrets so they don't overlap.
- **No logs through Anvil.** Developers read logs in the console, with access
  the platform team grants. `anvil service` has no logs command, and Anvil
  doesn't hand out access itself. Without the platform team's step, the
  console shows permission errors.
- **Other runtime access.** Anything besides secrets (Cloud SQL, ...) is
  granted outside Anvil, except what an add-on grants.
- **Secrets are mounted at deploy.** A rotated `latest` secret reaches the
  service on its next deploy, not before.
- **Repository renames.** CI is trusted by repository name
  (`attribute.repository`). Anvil never renames repositories; one renamed by
  hand loses its deploy access, and a new repository given the old name
  would gain it.
