# ww-edge

The front door of the WilleyWranch droplet. One Caddy container listens on ports 80 and 443 and forwards each
request, by the hostname it was sent to, to the right app's container. This is a **reverse proxy** with
**host-based routing**.

```
Browser ─▶ Cloudflare (proxied) ─▶ droplet :443 ─▶ ww-edge Caddy ─┬─▶ composer-v2:3010     (Camporee Conductor v2)
                                                                  ├─▶ landing:3002 …       (Camporee Conductor v1)
                                                                  └─▶ <app>:<port>         (any other app)
```

- **Apps publish no ports.** Each app's compose file joins the external Docker network `edge`, and Caddy reaches
  the app by container name (`reverse_proxy <container>:<port>`). Only Caddy is reachable from outside.
- **Apps start and stop on their own.** A stopped app's sites answer 502; every other site keeps working.
- **One file per app** in `caddy/sites/`. The main `caddy/Caddyfile` only holds shared settings and imports them.

## Layout

| File                         | What it is                                                                              |
| ---------------------------- | --------------------------------------------------------------------------------------- |
| `compose.yaml`               | Caddy on 80/443 and the shared `edge` network                                           |
| `compose.v1.yaml`            | Until Camporee Conductor v1 retires: Caddy also joins v1's network                      |
| `caddy/Caddyfile`            | Shared settings (`cloudflare_origin`), then `import sites/*.caddy`                      |
| `caddy/sites/<app>.caddy`    | One app's hostnames                                                                     |
| `.env.example`               | Copy to `.env` on the droplet (`COMPOSE_FILE`)                                          |
| `test/smoke.sh`              | Starts ww-edge with a stub app on spare ports and checks every hostname; leaves nothing |

## HTTPS

Every Camporee Conductor hostname is proxied by Cloudflare with SSL mode **Full**. Cloudflare holds the public
certificate; Caddy uses its own internal certificate (`import cloudflare_origin`) for the Cloudflare → droplet hop.

A domain that is **not** proxied by Cloudflare leaves out `import cloudflare_origin`, and Caddy fetches a real
Let's Encrypt certificate for it automatically (port 80 must stay open for that).

## Add an app

1. In the app's compose file, join the network and publish no ports:

   ```yaml
   services:
     web:
       container_name: myapp
       networks: [edge]
   networks:
     edge:
       external: true
   ```

2. Add `caddy/sites/myapp.caddy`:

   ```caddy
   myapp.example.com {
   	import cloudflare_origin
   	reverse_proxy myapp:3000
   }
   ```

3. Run `test/smoke.sh` after adding a stub alias and a `check` line for the new host, commit, and on the droplet:

   ```sh
   cd ~/ww/ww-edge && git pull
   docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile
   ```

   A reload is hot: no restart, no dropped requests. A broken file is refused and the old config keeps running.

## On the droplet

Everything the droplet runs lives under `~/ww` (WilleyWranch): `~/ww/ww-edge`, `~/ww/composer-v2`,
`~/ww/camporee-conductor` (v1). `~/ws` is a symlink to `~/ww` **only for v1**: v1's containers bind-mount their code
from `~/ws/camporee-conductor/...`, so removing the symlink breaks v1 at its next restart. Remove it when v1 retires.

```sh
ssh conductor
cd ~/ww/ww-edge
cp .env.example .env          # once; COMPOSE_FILE adds compose.v1.yaml while v1 runs
docker compose up -d          # start (or apply a compose.yaml change)
docker compose logs -f caddy  # watch requests and errors
docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile   # after a site change
```

### First switchover from v1's Caddy (one time)

v1's Caddy (`camporee-caddy`, in v1's compose project) holds ports 80 and 443 until this is done. The sites are
unreachable for a few seconds between steps 2 and 3.

1. `cd ~/ww/ww-edge && cp .env.example .env && docker compose pull`
2. `cd ~/ww/camporee-conductor && docker compose stop caddy`
3. `cd ~/ww/ww-edge && docker compose up -d`
4. Check every hostname (below).

**Roll back:** `cd ~/ww/ww-edge && docker compose down`, then `cd ~/ww/camporee-conductor && docker compose start caddy`.

Afterwards, never `docker compose up` all of v1's project without naming services: that would start v1's Caddy
again, and it would fail on the busy ports. Name the services, e.g. `docker compose up -d composer collator`.

### Check every hostname

```sh
for h in camporeeconductor.com composer.camporeeconductor.com collator.camporeeconductor.com \
         demo.camporeeconductor.com collator-demo.camporeeconductor.com composer-demo.camporeeconductor.com \
         v2.camporeeconductor.com; do
  printf '%-40s %s\n' "$h" "$(curl -s -o /dev/null -w '%{http_code}' https://$h/)"
done
```

Every line should be 200 (or a 30x redirect), never 502 or 5xx.
