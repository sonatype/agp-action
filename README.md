<!--
    Copyright (c) 2011-present Sonatype, Inc. All rights reserved.
    Includes the third-party code listed at http://links.sonatype.com/products/clm/attributions.
    "Sonatype" is a trademark of Sonatype, Inc.
-->

# AGP GitHub Action

AI-powered dependency upgrades for npm projects using the Agentic Patches (AGP) CLI.

## Quick Start

```yaml
name: Dependency Upgrades
on:
  schedule:
    - cron: '0 9 * * 1'  # Every Monday at 9am
  workflow_dispatch:

jobs:
  upgrade:
    runs-on: ubuntu-latest
    permissions:
      contents: write       # Required to push branches
      pull-requests: write  # Required to create PRs
      id-token: write       # Required to request a scoped token from Sonatype Guide
    steps:
      - uses: actions/checkout@v4

      - name: Run AGP
        uses: sonatype/agp-action@v1
        with:
          create-pr: true
        env:
          ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
          AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
```

### Pull requests open as `sonatype-guide[bot]` or your own App's bot

By default the action exchanges the GitHub Actions OIDC JWT for a short-lived
GitHub App installation access token, scoped to the current repository with
`contents:write` + `pull_requests:write`. PRs and commits are attributed to
`sonatype-guide[bot]` with the green Verified badge. No PATs or long-lived
secrets required.

A self-hosted broker configured with your own GitHub App is chosen with the
`AGP_API_URL` variable. Commits are then authored and committed as that App's
bot, which the broker names in its response as `actor`. A self-hosted broker
must return `actor` for this; when it does not, commits fall back to
`sonatype-guide[bot]` unless you set the `git-user-name` and `git-user-email`
inputs.

Prerequisites:

1. Install the broker's GitHub App on the target repository: the
   [Sonatype Guide GitHub App](https://github.com/apps/sonatype-guide) for
   Sonatype's broker, or your own App for a self-hosted one.
2. Declare `permissions: id-token: write` on the job (as shown above).

If you need to opt out (air-gapped runners, GitHub Enterprise Server without
OIDC federation, or local debugging), pass a token via the `github-token`
input. PRs in that case will be authored by whoever owns the supplied token:

```yaml
      - uses: sonatype/agp-action@v1
        with:
          create-pr: true
          github-token: ${{ secrets.MY_PAT }}
```

## Docker Image Registry

This action uses a **pre-built Docker image** instead of building from Dockerfile on every run. This significantly improves performance.

> [!IMPORTANT]
> **Only the official public image `sonatype/agp:latest` on Docker Hub is officially supported.**
> The `docker-image`, `docker-username`, and `docker-password` inputs let you override the source (e.g. a pinned tag, an internal mirror, or a private registry), but Sonatype does **not** officially support custom, mirrored, or private registries. Use them at your own risk.

### Default: Public Docker Hub Image

By default, the action pulls from `sonatype/agp:latest` on Docker Hub (public, no authentication required):

```yaml
- uses: sonatype/agp-action@v1
  with:
    create-pr: true
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
```

### Option: Custom Image (not officially supported)

To pull a different image (e.g. a pinned tag or a mirror), override `docker-image`:

```yaml
- uses: sonatype/agp-action@v1
  with:
    create-pr: true
    docker-image: sonatype/agp:1.2.3
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
```

### Option: Private Registry (not officially supported)

To pull from a private registry, override `docker-image` and supply credentials. The action extracts the registry hostname from `docker-image` and logs in before pulling:

```yaml
- uses: sonatype/agp-action@v1
  with:
    create-pr: true
    docker-image: docker-all.repo.sonatype.com/sonatype/agp:latest
    docker-username: ${{ secrets.DOCKER_USERNAME }}
    docker-password: ${{ secrets.DOCKER_PASSWORD }}
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
```

## Inputs

| Input | Required | Default | Description |
|-------|----------|---------|-------------|
| `mode` | No | `full` | Run mode: `full` (all updates) or `security` (only vulnerable packages) |
| `vulnerabilities` | No | | JSON array of vulnerabilities to fix (for security mode, provided via workflow_dispatch) |
| `working-directory` | No | `.` | Directory containing package.json |
| `node-version` | No | `22` | Node.js version (20 or 22) |
| `create-pr` | No | `false` | Create GitHub PRs for upgrades |
| `draft-pr` | No | `false` | Create PRs as drafts |
| `enable-agent` | No | `true` | Enable AI agent for fixing validation failures |
| `max-fix-attempts` | No | `3` | Maximum AI fix attempts per group |
| `dry-run` | No | `false` | Preview changes without applying them |
| `group` | No | | Apply only a specific group by ID |
| `validation-commands` | No | | Commands to validate upgrades (newline-separated) |
| `npmrc-content` | No | | `.npmrc` file content for private registry authentication |
| `netrc-content` | No | | `.netrc` file content for private pip/uv index authentication. See [Private pip/uv Index](#private-pipuv-index) |
| `maven-settings-xml` | No | | Maven `settings.xml` content for private repository authentication (Maven builds only) |
| `gradle-init-script` | No | | Gradle init script content for private repository authentication (Gradle builds only). See [Private Gradle Repositories](#private-gradle-repositories) |
| `anthropic-base-url` | No | | Custom Anthropic API endpoint |
| `docker-image` | No | `sonatype/agp:latest` | Fully-qualified Docker image path (registry + tag) to pull the AGP image from |
| `docker-username` | No | | Docker registry username (for private registries only; used with `docker-password`) |
| `docker-password` | No | | Docker registry password (for private registries only; used with `docker-username`) |
| `skip-docker-pull` | No | `false` | Skip pulling the Docker image (for local testing with pre-built images) |
| `mount-docker-socket` | No | `false` | Bind-mount the host Docker socket into the AGP container to enable container-based tools (Testcontainers, Docker Compose) during setup and validation. **Container-escape risk — see [Security](#security).** |
| `config-path` | No | `agp.yml` | Path to the effective `agp.yml` written by the gate action. Read to resolve the governed Bedrock role (`agent.awsRole`). |
| `audience` | No | _(Sonatype's cloud service, `https://guide.sonatype.com`)_ | OIDC audience requested for the GitHub Actions token sent to Sonatype Guide. Leave it empty for Sonatype's cloud service. On a self-hosted installation set it to your Nexus IQ Server base URL, and point `AGP_API_URL` at the same installation. See [Self-hosted Nexus IQ Server](#self-hosted-nexus-iq-server). |
| `verbose` | No | `false` | Enable verbose output (may expose sensitive data in logs) |
| `github-token` | No | _(minted via OIDC)_ | Override for the token used to push commits and open PRs. When unset, the action mints a scoped token from Sonatype Guide's broker so PRs open as the minting App's bot (`sonatype-guide[bot]` for Sonatype's). |
| `git-user-name` | No | The minting App's bot (`sonatype-guide[bot]` for Sonatype's) when broker is used, otherwise `AGP Bot` | Git user name for commits. |
| `git-user-email` | No | `<user-id>+<bot-login>@users.noreply.<server-host>` when broker is used (`github.com` unless the job runs on GHES), otherwise `agp-bot@sonatype.com` | Git user email for commits. The broker-derived default is required for GitHub to show the Verified bot badge. |

### Self-hosted Nexus IQ Server

A self-hosted installation accepts only OIDC tokens addressed to itself. Set the main action's `audience`, the gate's `audience` and the `AGP_API_URL` environment variable to the same Nexus IQ base URL. The action warns when `audience` is set while `AGP_API_URL` still points at Sonatype's cloud broker.

```yaml
env:
  AGP_API_URL: https://iq.example.com

jobs:
  gate:
    runs-on: ubuntu-latest
    permissions:
      id-token: write
      contents: read
    steps:
      - uses: actions/checkout@v4
      - uses: sonatype/agp-action/gate@v1
        with:
          audience: https://iq.example.com
  agp:
    needs: gate
    runs-on: ubuntu-latest
    permissions:
      id-token: write
      contents: write
      pull-requests: write
    steps:
      - uses: actions/checkout@v4
      - uses: sonatype/agp-action@v1
        with:
          audience: https://iq.example.com
```

### GitHub Enterprise Server

The action forwards the job's `GITHUB_SERVER_URL` into the Agent P container, so the CLI pushes and opens pull requests on your GHES host instead of github.com. On GHES the default commit e-mail uses `users.noreply.<ghes-host>`, for example `7+acme-iq[bot]@users.noreply.ghes.example.com`. A `git-user-email` you set is kept as given. The container needs a version of the `sonatype/agp` image that reads `GITHUB_SERVER_URL`; with an older image the variable is ignored and behaviour is unchanged.

- **Mirrors.** Without GitHub Connect, mirror these repositories onto GHES with their tags and reference the mirrors in your workflows: `sonatype/agp-action`, `docker/login-action` and `aws-actions/configure-aws-credentials`. Re-run the mirror when you upgrade the action. `actions/checkout` must be a tag your GHES bundles.
- **Image access.** The runner needs Docker and access to `sonatype/agp` on Docker Hub. If it cannot reach Docker Hub, point the Docker daemon's `registry-mirrors` at an internal registry that holds the image, or set `docker-image` to a path in your own registry together with `docker-username` and `docker-password`. A custom registry is not officially supported (see [Docker Image Registry](#docker-image-registry)).
- **Private CA.** The container has its own trust stores, separate from the runner's. If GHES or Nexus IQ Server uses a certificate from a private CA, build a derived `sonatype/agp` image that adds your CA to the container's trust stores, and set `NODE_EXTRA_CA_CERTS` to the CA file. Point `docker-image` at that image. The action has no CA input.

## Security

The `mount-docker-socket` input (default `false`) bind-mounts the host's `/var/run/docker.sock` into the AGP container so container-based tools such as Testcontainers or Docker Compose can run during setup and validation.

> **Enabling this input gives any code executed inside the AGP container full access to the host Docker daemon.** AGP runs commands from the target repository — build scripts, dependency install hooks (`postinstall`, `preinstall`), and AI-driven fix attempts — all as the `agp` user, which is exactly the user with socket access. A malicious `postinstall`, a compromised transitive dependency, or a prompt-injected command can therefore issue Docker commands to the host: mounting host paths, launching privileged containers, or exfiltrating runner data. Effectively, mounting the socket is a container-escape surface.

Only set `mount-docker-socket: true` when Docker-in-Docker is genuinely required by your validation steps, and only on workloads you trust.

The action's cleanup stops only the AGP container. Containers started through the socket keep running after the job is cancelled or the step is killed.

## Environment Variables

| Variable | Required | Description |
|----------|----------|-------------|
| `ANTHROPIC_API_KEY` | Only for the `anthropic` provider | API key for Claude AI. Not used when `agent.provider` is `bedrock`. |
| `AGP_API_TOKEN` | Yes | Token for AGP run tracking |
| `GITHUB_TOKEN` | No | Legacy fallback token. Prefer the `github-token` input or OIDC (default). Ignored when the OIDC broker is used. |

## AI Provider Authentication

How the AI Fix agent authenticates depends on `agent.provider` in your Sonatype Guide configuration.

### Bedrock (governed role, no workflow changes)

When `agent.provider` is `bedrock` and `agent.awsRole` is set in Sonatype Guide, this action
assumes that role for you over GitHub OIDC before starting the container. `agent.awsRegion` must
be set as well — the assume-role step requires a region, so a role without one fails the step with
a named error rather than being silently skipped. Your workflow needs
nothing beyond the `id-token: write` permission it already grants:

```yaml
permissions:
  contents: write
  pull-requests: write
  id-token: write   # required
```

The role ARN is governed centrally, so onboarding a repository requires no workflow edit and
rotating the role does not touch any repository. There is no secret to configure — an IAM role
ARN is an identifier, not a credential.

Two things must be set up on the AWS side, once per role:

1. **Trust policy** — the role must accept GitHub's OIDC provider for each repository that uses
   it. The `sub` claim looks like `repo:<owner>/<repo>:ref:refs/heads/main`, so a role scoped to
   one repository rejects the others until they are added.
2. **Permissions** — `bedrock:InvokeModel` (and `bedrock:InvokeModelWithResponseStream`) on the
   model or inference profile named by `agent.model`. Note that an inference profile in another
   AWS account needs a cross-account grant; a policy that only allows
   `arn:aws:bedrock:*::foundation-model/...` does not cover one.

The action requests a 90-minute STS session, because the default one hour expires mid-run on
longer jobs and every Bedrock call afterwards fails with `403 authentication_failed`. The role's
`MaxSessionDuration` **must** be at least `5400` seconds: `AssumeRole` rejects a request whose
requested duration exceeds it, so a role left at the 3600s default fails the step outright rather
than quietly getting a shorter session.

If `agent.awsRole` is not set, this step is skipped entirely and any AWS credentials your
workflow established itself are used unchanged.

### Anthropic API

When `agent.provider` is `anthropic`, set `ANTHROPIC_API_KEY` in the job environment:

```yaml
      - name: Run AGP
        uses: sonatype/agp-action@v1
        env:
          ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
```

## Repository Setup

Before using this action, configure your repository to allow GitHub Actions to create pull requests:

1. Go to **Repository Settings** → **Actions** → **General**
2. Scroll to **Workflow permissions**
3. Enable: ☑️ **"Allow GitHub Actions to create and approve pull requests"**
4. Click **Save**

Additionally, ensure the following labels exist in your repository (the action will use them to tag PRs):
- `dependencies` - For dependency update PRs
- `automated` - For automated changes

You can create these labels manually or they will be created automatically when AGP runs.

## Outputs

| Output | Description |
|--------|-------------|
| `run-id` | AGP run tracking ID |
| `groups-upgraded` | Number of groups successfully upgraded |
| `groups-failed` | Number of groups that failed |
| `pr-urls` | JSON array of created PR URLs |

## Versioning

This action follows semantic versioning:

```yaml
# Recommended: Use major version tag for compatible updates
uses: sonatype/agp-action@v1

# Pin to exact version
uses: sonatype/agp-action@v1.0.0

# Latest (not recommended for production)
uses: sonatype/agp-action@main
```

## Usage Examples

### Security Mode (Vulnerability Fixes Only)

Security mode is designed to be triggered by **Sonatype Guide** when vulnerabilities are discovered. Guide dispatches the workflow with vulnerability data, and AGP fixes only those specific packages.

**Workflow setup for Guide integration:**

```yaml
name: AGP Security Fixes
on:
  workflow_dispatch:
    inputs:
      mode:
        description: 'Run mode'
        required: false
        default: 'full'
      vulnerabilities:
        description: 'JSON array of vulnerabilities (provided by Guide)'
        required: false

jobs:
  security-fixes:
    runs-on: ubuntu-latest
    permissions:
      contents: write
      pull-requests: write
    steps:
      - uses: actions/checkout@v4

      - name: Fix Security Vulnerabilities
        uses: sonatype/agp-action@v1
        with:
          mode: ${{ github.event.inputs.mode }}
          vulnerabilities: ${{ github.event.inputs.vulnerabilities }}
          create-pr: true
          validation-commands: |
            npm run build
            npm test
        env:
          ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
          AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

**What happens in security mode:**
1. Sonatype Guide detects a vulnerability affecting your project
2. Guide triggers the workflow via GitHub API with vulnerability data
3. AGP filters recommendations to only affected packages
4. Creates PRs with security context (CVE IDs, severity, etc.)

**Vulnerability data format:**
```json
[
  {
    "name": "lodash",
    "severity": "high",
    "cveId": "CVE-2021-23337",
    "ghsaId": "GHSA-35jh-r3h4-6jhm",
    "summary": "Prototype pollution in lodash"
  }
]
```

### Basic Usage with PR Creation

```yaml
- name: Run AGP
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

### Dry Run (Preview Only)

```yaml
- name: Preview Upgrades
  uses: sonatype/agp-action@v1
  with:
    dry-run: true
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
```

### With Custom Validation Commands

```yaml
- name: Run AGP with Validation
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
    validation-commands: |
      npm run build
      npm test
      npm run lint
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

### With Node.js 20

```yaml
- name: Run AGP
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
    node-version: '20'
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

### Custom Git Configuration

Customize the Git author for commits and PRs:

```yaml
- name: Run AGP
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
    git-user-name: "MyCompany Bot"
    git-user-email: "bot@mycompany.com"
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

### Using Outputs

```yaml
- name: Run AGP
  id: agp
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}

- name: Report Results
  run: |
    echo "Run ID: ${{ steps.agp.outputs.run-id }}"
    echo "Groups upgraded: ${{ steps.agp.outputs.groups-upgraded }}"
    echo "Groups failed: ${{ steps.agp.outputs.groups-failed }}"
    echo "PR URLs: ${{ steps.agp.outputs.pr-urls }}"
```

## Enterprise Features

### Private NPM Registry

For projects using a private npm registry (like Nexus or Artifactory), provide your `.npmrc` content with the authentication token already included:

1. Create your `.npmrc` file with the token:
   ```ini
   registry=https://nexus.company.com/repository/npm-group/
   //nexus.company.com/repository/npm-group/:_authToken=YOUR_TOKEN_HERE
   ```

2. Store the file content as a GitHub secret (`NPM_REGISTRY_AUTH`)

3. Use in your workflow:
   ```yaml
   - name: Run AGP
     uses: sonatype/agp-action@v1
     with:
       create-pr: true
       npmrc-content: ${{ secrets.NPM_REGISTRY_AUTH }}
     env:
       ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
       AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
       GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
   ```

### Private pip/uv Index

For Python projects whose pip or uv index requires credentials (for example a `[[tool.uv.index]]`
entry pointing at Nexus), provide `.netrc` content. It is mounted read-only as `~/.netrc` in the
container, and uv and pip both read that file. Without it, steps such as `uv lock` fail with
`401 Unauthorized`.

```yaml
- name: Run AGP
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
    netrc-content: |
      machine sonatype.repo.sonatype.app
      login ${{ secrets.UV_USER }}
      password ${{ secrets.UV_PASSWORD }}
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

`UV_USER` and `UV_PASSWORD` are example secret names. Create them (or your own) as repository or
organization secrets, or pass the values from another source.

The `machine` value must be the bare hostname of the index URL in `pyproject.toml`: no scheme and no port. For `https://nexus.company.com:8443/repository/pypi/simple` use `machine nexus.company.com`. A scheme or port in `machine` makes uv and pip skip the entry without an error, and you get the same 401. Don't add a `default` entry: it sends the credentials to every host, including PyPI.

If a password contains whitespace, wrap it in double quotes. Write a literal backslash as `\\`. Unquoted whitespace or a single backslash sends no credentials or the wrong ones, and you get the same 401.

The content is written to a file in a private directory under `RUNNER_TEMP` and removed when the
step ends. A final step of the action removes it again, and stops the agent container, when the
`Run AGP` step fails, is cancelled or its shell is killed. If the runner process itself is killed,
the runner deletes the file when its next job starts, but the agent container (labelled
`agp-action.runner`) keeps running until a later run of this action on the same runner removes it.
It is mounted as a file (mode 644, readable by the container's `agp` user) instead of an environment
variable, so the agent's environment sanitizer cannot strip it. That also means anything running as
`agp` in the container can read it: the agent's shell tools, validation commands and any build
backend that `uv lock` or pip runs. Use a read-only service account scoped to the index, not a
personal or write-capable credential. The `maven-settings-xml` and `gradle-init-script` files have
the same exposure. `npmrc-content` does too, and its value is also passed into the container as the
`INPUT_NPMRC_CONTENT` environment variable.

### Private Gradle Repositories

Gradle does not read Maven's `settings.xml`, so `maven-settings-xml` has no effect on a Gradle
build. Use `gradle-init-script` instead. The content is mounted as `~/.gradle/init.gradle`,
which Gradle applies to every build in the container — the project's `build.gradle`,
`settings.gradle` and validation commands stay unchanged, so local and existing CI builds are
unaffected.

```yaml
- name: Run AGP
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
    gradle-init-script: |
      allprojects {
        repositories {
          maven {
            url = 'https://nexus.company.com/repository/maven-private/'
            credentials {
              username = '''${{ secrets.MAVEN_USER }}'''
              password = '''${{ secrets.MAVEN_PASSWORD }}'''
            }
          }
        }
      }
```

The credentials are interpolated into Groovy source. With plain `'...'` quoting, a `'` in a secret
ends the string early, and a single `'` makes Gradle fail with
`Could not compile initialization script '/home/agp/.gradle/init.gradle'.` followed by
`> startup failed:` and the offending line. The job log masks the secret in that line only if it
is passed unchanged as `${{ secrets.NAME }}`. Several quotes can give
`Could not get unknown property` instead (for example `pa'ss'word`) or `Could not find method`
(for example `pa''ss`). These two errors print parts of the secret, which the log does not mask;
rotate the secret if you see them. The `'''...'''` quoting above tolerates a `'`, including one at
the start or end of the secret.

Groovy still processes backslash escapes inside `'''...'''`, so a backslash in a secret can change
it (`\n` becomes a newline and `\\` becomes one backslash) or stop the script compiling, and a
literal `'''` in a secret ends the string early and fails the same way.

For builds that resolve plugins from the private repository as well, add a matching
`settingsEvaluated { settings -> settings.pluginManagement.repositories { ... } }` block.

### Proxy Support

For environments behind a corporate proxy, pass the proxy environment variables:

```yaml
- name: Run AGP
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
    HTTP_PROXY: http://proxy.company.com:8080
    HTTPS_PROXY: http://proxy.company.com:8080
    NO_PROXY: localhost,127.0.0.1,.company.com
```

### Custom Anthropic Endpoint

For VPC deployments or Anthropic API proxies:

```yaml
- name: Run AGP
  uses: sonatype/agp-action@v1
  with:
    create-pr: true
    anthropic-base-url: https://anthropic-proxy.company.com
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

### Monorepo Support

For monorepos, specify the working directory:

```yaml
- name: Run AGP on packages/frontend
  uses: sonatype/agp-action@v1
  with:
    working-directory: packages/frontend
    create-pr: true
  env:
    ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
    AGP_API_TOKEN: ${{ secrets.AGP_API_TOKEN }}
    GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

## Configuration File

AGP looks for an `agp.yml` configuration file in your project. If found, it will be used instead of inline `validation-commands`:

```yaml
# agp.yml
version: "1"
validation:
  enabled: true
  commands:
    - npm run build
    - npm test
agent:
  enabled: true
  maxFixAttempts: 3
pr:
  labels:
    - dependencies
    - automated
```

## Lightweight Gate (skip paused repositories)

The `gate` composite action (`sonatype/agp-action/gate`) is a fast, Docker-free pre-check.
It fetches the governed effective `agp.yml` from Sonatype Guide over GitHub OIDC, writes it
to the workspace, and emits a `directive` output of `run` or `paused`. Pairing it with the
heavy AGP action in a two-job workflow means a paused (or fail-closed) repository never pulls
the AGP Docker image.

The gate is **fail-closed**: if Guide returns anything other than HTTP 200, it fails the step
*without touching any committed `agp.yml`* (the response is staged outside the workspace and
only moved into place after a verified 200), so a run never proceeds against a stale config.

Configuration is governed centrally in the Sonatype Guide dashboard (org + repo level), so the
effective `agp.yml` is **downloaded fresh on every run** — UI changes take effect on the next run
— and is no longer meant to live in your repository. To keep that generated file from looking like
a pending change (which trips AGP's "Uncommitted changes in working directory" pre-flight check),
the gate adds an anchored entry for it to the checkout's `.git/info/exclude`, which is repo-local
and never versioned, so nothing in your tree changes. **If `agp.yml` is currently committed**, the
gate logs a warning: untrack it with `git rm --cached agp.yml` and commit, so the committed copy
stops conflicting with the governed config (a tracked file cannot be hidden by `info/exclude`).

### Inputs

| Input | Default | Description |
|-------|---------|-------------|
| `guide-url` | `""` (empty) | Base URL of the Sonatype Guide API. Must be HTTPS. The action manifest declares an empty default; the effective fallback (`$AGP_API_URL`, then `https://api.guide.sonatype.com`) is resolved in `scripts/gate.sh`. |
| `audience` | `https://guide.sonatype.com` | OIDC audience expected by Sonatype Guide. Leave at the default for Sonatype's cloud service; set it to your Nexus IQ base URL on a self-hosted installation. See [Self-hosted Nexus IQ Server](#self-hosted-nexus-iq-server). |
| `config-path` | `agp.yml` | Where to write the rendered `agp.yml`. Must be a relative path inside the workspace; absolute paths, `..` segments, control characters (a newline would smuggle extra patterns into the git-exclude entry below), and paths resolving outside `$GITHUB_WORKSPACE` via symlinks are rejected (fail-closed). The written file is marked git-excluded locally (`.git/info/exclude`), so it never appears as a pending change. In the two-job pattern this file is local to the **gate** job's runner — only the `directive` output crosses to the AGP job. It's useful when you run the gate inline in the same job as AGP, or want to upload/inspect the rendered config as an artifact. |

### Outputs

| Output | Description |
|--------|-------------|
| `directive` | `run` or `paused` — whether the dependent AGP job should proceed. |

### Two-job workflow example

```yaml
jobs:
  gate:
    runs-on: ubuntu-latest
    permissions:
      id-token: write        # required for OIDC
      contents: read         # required for actions/checkout on private/internal repos
    outputs:
      directive: ${{ steps.gate.outputs.directive }}
      outcome: ${{ steps.gate.outcome }}
    steps:
      - uses: actions/checkout@v4
      # continue-on-error keeps a transient Guide outage from failing this job red; the
      # agp job's if: below treats anything but a successful 'run' as "skip" (fail-closed).
      - id: gate
        uses: sonatype/agp-action/gate@v1
        continue-on-error: true

  agp:
    needs: gate
    if: needs.gate.outputs.outcome == 'success' && needs.gate.outputs.directive == 'run'
    runs-on: ubuntu-latest
    permissions:
      id-token: write        # required for OIDC (gate re-run + AGP token broker)
      contents: write        # AGP pushes the upgrade branch
      pull-requests: write   # AGP opens the upgrade PR
    steps:
      - uses: actions/checkout@v4   # needed so the Docker action can git push / open the upgrade PR
      # Re-run the gate here so the governed agp.yml is materialised into THIS job's
      # workspace (jobs don't share a workspace), then run the Docker action against it.
      # Re-checking the directive closes the small race where the repo is paused between
      # the two job starts. continue-on-error means a transient Guide outage on this second
      # gate SKIPS the AGP step (via the outcome check) rather than failing the job red.
      - id: gate
        uses: sonatype/agp-action/gate@v1
        continue-on-error: true
      - if: steps.gate.outcome == 'success' && steps.gate.outputs.directive == 'run'
        uses: sonatype/agp-action@v1
        with:
          create-pr: "true"
```

> **Note:** a job-level `permissions:` map zeroes every scope you don't list, so each job
> must list the scopes it needs — e.g. `contents: read` on the gate job for `actions/checkout`
> on private/internal repositories. Jobs do **not** share a workspace: the `agp.yml` the gate
> writes is local to the runner it ran on. Only the `directive` output crosses between jobs,
> so the `agp` job re-runs the gate to fetch the governed `agp.yml` into its own workspace
> before invoking the Docker action. The `agp` job still needs `actions/checkout` (the Docker
> action operates on the checked-out tree to push the branch and open the PR) and
> `contents: write` (to push that branch).
>
> **Transient outages (consistent across both gates):** because the gate is fail-closed, an
> unreachable Guide makes the gate step exit non-zero. **Both** gate invocations use
> `continue-on-error: true` with an `outcome == 'success'` guard, so a brief Guide blip
> uniformly **skips** the AGP work rather than posting a red, false-positive failure — the
> outcome no longer depends on which side of the job boundary the blip lands. Trade-off: a
> genuine, sustained Guide outage shows up as a *skipped* run, not a failure, so pair this
> with your own alerting if you need to be paged on prolonged unavailability. (If you'd
> rather fail loud, drop `continue-on-error` from both gates and the `outcome` guards.)
>
> **Workspace file:** the gate writes the governed config to `config-path` (default `agp.yml`)
> by staging it outside the workspace and moving it into place only after a verified HTTP 200
> + containment check. A committed file of that name is **replaced atomically on success** and
> **left intact on a fail-closed outcome** (it is never deleted). In the two-job pattern each
> job runs on a fresh runner, so this only matters for the inline-single-job pattern. The file is
> also added to the checkout's `.git/info/exclude` on success, so `git status` stays clean and the
> generated config can never be mistaken for a change you made.
>
> **Latency:** the gate bounds each Guide/OIDC call at `--max-time 10` with up to 2 retries,
> so an unreachable Guide fails closed in roughly **35–75s per job** (two calls) rather than
> hanging. Size each job's `timeout-minutes` accordingly.

## Troubleshooting

### Authentication Errors

**Problem:** "ANTHROPIC_API_KEY not set" or API authentication fails

**Solution:** Ensure you've added the `ANTHROPIC_API_KEY` secret to your repository:
1. Go to Repository Settings > Secrets and variables > Actions
2. Add `ANTHROPIC_API_KEY` with your Anthropic API key

### PR Creation Fails

**Problem:** PRs are not being created, or you see: "GitHub Actions is not permitted to create or approve pull requests"

**Solutions:**
1. **Enable GitHub Actions to create PRs** (most common issue):
   - Go to Repository Settings → Actions → General
   - Under "Workflow permissions", enable: ☑️ "Allow GitHub Actions to create and approve pull requests"
   - Click Save

2. **Add required permissions to workflow**:
   ```yaml
   permissions:
     contents: write
     pull-requests: write
   ```

3. **Ensure labels exist**:
   - Create `dependencies` and `automated` labels in your repository
   - Or let AGP create them automatically on first run

### Private Registry Authentication

**Problem:** npm install fails with 401 or 403 errors

**Solutions:**
- Verify your `.npmrc` content is valid (raw file content, not base64-encoded)
- Ensure the token in your `.npmrc` is valid and not expired
- Check that the registry URL is correct (with or without trailing slash)

### Node.js Version Issues

**Problem:** Build fails due to Node.js compatibility

**Solution:** Try a different Node.js version:
```yaml
with:
  node-version: '20'  # or '22'
```

### Uncommitted changes in working directory

**Problem:** the run stops with `✗ Uncommitted changes in working directory. Please commit or stash first.`

**Solution:** the gate now adds the config it writes (`config-path`, default `agp.yml`) to the
checkout's local `.git/info/exclude`, so the governed config no longer registers as a pending
change. Upgrade to a gate version that includes this fix, and if `agp.yml` is **committed** to your
repository, untrack it — configuration is governed centrally in Sonatype Guide and re-fetched on
every run, so a tracked copy only ever shows up as a spurious modification:

```bash
git rm --cached agp.yml && git commit -m "Untrack agp.yml (governed centrally in Sonatype Guide)"
```

Do **not** use `git update-index --assume-unchanged agp.yml`: it fails with
`fatal: Unable to mark file agp.yml` whenever the file is not already tracked.

Three other things can defeat the exclusion:

- A **negation** in the repository's own `.gitignore` (`!agp.yml`, or a broad `!*.yml`) re-includes
  the file and overrides `.git/info/exclude`, so `git status` keeps reporting `?? agp.yml`. Drop that
  negation, or narrow it.
- A checkout whose **workspace is not the repository root** — `actions/checkout` with `path:`, or a
  self-hosted work directory nested inside another repository. `git` resolves upwards, so the entry
  would land in the wrong repository; the gate detects this, warns, and writes nothing rather than
  leaving a silently ineffective entry.
- `git clean -fdx` (note the `-x`) deletes ignored *and* excluded files, so a cleanup step using it
  removes the governed config mid-job. Plain `git clean -fd` leaves it alone.

On a long-lived checkout with **linked worktrees**, note that `.git/info/exclude` is shared across
all of them by design — that is what makes the exclusion effective at all, since a per-worktree
exclude file is ignored by git. The pattern therefore also hides `agp.yml` in sibling worktrees where
the gate never ran.

### Verbose Logging

Verbose mode logs the full AI conversation, including tool-call arguments such as file content. Only enable it for debugging sessions — do not leave it on permanently or in scheduled runs.

```yaml
with:
  verbose: true
```

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md) for development instructions.

## License

Copyright (c) Sonatype, Inc. All rights reserved.
