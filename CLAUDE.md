# CLAUDE.md — ww-edge

The droplet's front door: one Caddy reverse proxy routing by hostname to apps on the shared `edge` Docker
network. Read [README.md](README.md) first; it is the runbook.

- Every app gets its own file in `caddy/sites/`. Apps publish no ports; Caddy reaches them by container name.
- After any change, run `test/smoke.sh` (add a stub alias in `test/compose.test.yaml` and a `check` line for a new
  hostname). It uses its own project, network and spare ports, and leaves nothing running.
- Changes on the droplet are `git pull` plus a hot `caddy reload`. Never stop or restart the Caddy container for a
  site change. Ask Jim before any command on the droplet.
- No secrets in this repo.
