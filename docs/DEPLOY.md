# Oracle VM deployment

A push to `main` deploys that exact commit through GitHub Actions, SSH and Docker Compose. You can also run **Deploy with Docker Compose** manually from `main` in GitHub Actions.

## One-time VM setup

Use the same Linux VM and SSH user as marketing. The user needs Git, Docker Engine, the Docker Compose v2 plugin with `up --wait` support, and `flock` on its noninteractive SSH PATH. Give that user permission to run Docker commands. Enable Docker at boot with `sudo systemctl enable --now docker`. Caddy runs directly on the VM.

Clone the repository at the path used by the workflow. For a private repository, configure a GitHub read-only deploy key for the VM so `git fetch` works unattended.

```bash
mkdir -p ~/repos
git clone git@github.com:mackawara/attachement.git ~/repos/attachement
cd ~/repos/attachement
cp .env.example .env.local
chmod 600 .env.local
docker compose version
```

Set the production values in `.env.local`, including `MONGODB_URI`, `NEXTAUTH_SECRET`, `NEXTAUTH_URL`, the `AUTH_GITHUB_*` and `AUTH_GOOGLE_*` OAuth credentials, `OPENAI_API_KEY`, and the allowed email list. Set `NEXTAUTH_URL` to the public HTTPS origin, for example `https://attachement.example.com`. Compose injects this file into the running container. The MongoDB address must be reachable from inside the container. Within the container, `localhost` refers to that container.

The Docker build uses placeholder values for compiling route modules. `.dockerignore` excludes environment files, local dependencies and local build output from the image build context.

Register these callback URLs with the respective OAuth providers, using your real hostname.

- GitHub uses `https://attachement.example.com/api/auth/callback/github`.
- Google uses `https://attachement.example.com/api/auth/callback/google`.

## GitHub secrets

Add these repository secrets under **Settings → Secrets and variables → Actions**. Use the same connection values as marketing. Each repository needs access to its secrets.

| Secret | Value |
| --- | --- |
| `ORACLE_VM_URL` | VM hostname or IP, without a protocol or path |
| `ORACLE_USERNAME` | SSH user that owns `~/repos/attachement` |
| `ORACLE_VM_PRIVATE_KEY` | Private SSH key authorized for that user |

The workflow discovers the VM's SSH host key with `ssh-keyscan`, following marketing's existing workflow. App credentials are read from the VM's `.env.local`.

## Caddy and networking

Point the app's DNS record at the VM. Replace the example hostname in `deploy/Caddyfile` and add its site block to `/etc/caddy/Caddyfile` alongside the existing sites.

```caddyfile
attachement.example.com {
    reverse_proxy 127.0.0.1:5179
}
```

Validate and reload Caddy after editing the shared configuration.

```bash
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo systemctl reload caddy
```

Allow public TCP ports 80 and 443 in the Oracle security list or network security group and the VM firewall. Permit SSH from the deployment runner. Keep port 5179 private. Confirm it is available before the first deploy. Caddy obtains and renews the domain's HTTPS certificate.

## Deploy and verify

Merge the pipeline into `main` to deploy, or run the workflow manually after it is on `main`. The VM extracts a fresh release under `~/.local/share/attachement/releases`, snapshots `.env.local`, and builds a uniquely tagged image for that attempt. A failed build leaves the serving container available. Builds run on the VM's CPU architecture.

The container runs the Next.js standalone server as the `node` user. Compose publishes the app on `127.0.0.1:5179`, recreates the `attachement` project's app container and waits up to 120 seconds for its health check. The check requires `/api/health` to report the expected commit. Replacing the container causes a brief interruption.

On success, the script updates `~/.local/share/attachement/current`. If activation fails, it starts the previous image with its saved environment and Compose configuration, waits for health, and reports a failed deployment. On a failed first deployment, it removes the failed project's container.

```bash
curl -fsS http://127.0.0.1:5179/api/health
curl -fsS https://attachement.example.com/api/health
docker ps --filter label=com.docker.compose.project=attachement
```

The health endpoint checks the running HTTP process and commit. Verify login and a database-backed page through the public domain after the initial setup.

The `unless-stopped` restart policy restores the app after Docker and VM restarts.

To inspect the active release's container logs, use its image tag and commit when loading its Compose configuration.

```bash
cd ~/.local/share/attachement/current
export DEPLOY_TAG="$(basename "$(pwd -P)")"
export DEPLOY_SHA="$(cat REVISION)"
docker compose logs --tail 50 app
```

Releases retain their source and a private snapshot of `.env.local` for rollback. Docker retains the tagged images. Monitor disk usage and remove older releases and images when needed, retaining the active release and its predecessor. Update the VM's source `.env.local` and rerun the workflow to apply credential changes.
