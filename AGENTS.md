# Hostbox (portainer-templates): notes for agents

Hostbox turns one Docker server into a hosting platform. `core/` is the platform: Traefik, Portainer, Authelia, CrowdSec and more. The other stacks are app templates that users deploy from Portainer. `README.md` is the user documentation. This file contains only the knowledge that an agent needs to change the repository.

## Layout

| Path | Purpose |
| --- | --- |
| `<stack>/docker-compose.yml` | One app stack for each template. |
| `<stack>/template.json` | The Portainer template of the stack. |
| `templates.json` | The Portainer app templates list. Portainer reads it from the `main` branch on GitHub. `build-templates.sh` generates it: do not edit it. |
| `build-templates.sh` | Builds `templates.json` from all `<stack>/template.json` files. It needs `jq`. |
| `core/` | The core stack. Start it with `setup.sh`, not with Portainer. |
| `zmigrate/` | Python tool (standard library only) that moves a stack and its ZFS volumes to a different server. Refer to `zmigrate/README.md`. |
| `restore/`, `mariadb/restore/` | Small ZFS snapshot and restore scripts for the server. |
| `docs/architecture.svg`, `logo/` | Images for the README. The architecture image contains a list of the templates. |
| `upload.sh`, `autoupload.sh` | Copy the working tree to `<host>:portainer-templates` with rsync. Do not run them unless the user asks. |

## How a deployment works

- A push to `main` publishes `templates.json` and the stacks to all servers that use the templates URL.
- Portainer clones the repository and deploys `repository.stackfile`. The `env` values of the template become compose variables.
- Do not use relative bind mounts (`./file`) in an app stack. They do not work in a stack from a template. There are two alternatives:
  1. **Preferred, for new stacks**: make the config file in an inline `entrypoint`/`command` script. Examples: `mosquitto`, `nodered`.
  2. Older stacks (`wordpress-ols`, `symfony-ols`, `magento`) mount files from `/root/portainer-templates/...`. This path is a copy of the repository on the server.
- In a compose file, write `$$` for a `$` that the container shell must see. A single `$` is compose interpolation.

## Add a template

`nodered` and `mosquitto` are the best examples. `openssh-server` is the example for a stack without a web interface. The older stacks contain obsolete patterns (`version:`, commented-out TLS labels). Do not copy these.

Change these files:

1. `<stack>/docker-compose.yml`
2. `<stack>/template.json`
3. `templates.json`: run `./build-templates.sh`. The generated file must be in the same commit.
4. `README.md`: add the title to the list in "Use the templates".

### Compose file conventions

- Start with a comment header: what the stack is, how to connect, where the data is, and the `NOTE:` and `CAUTION:` items. Users read it in the Portainer stack editor, and the template `note` refers to it.
- Use named volumes, each with `driver: ${VOLUME_DRIVER-zfs}`.
- Use `restart: unless-stopped`.
- Use `stop_grace_period: 0s` only if a sudden stop is safe. If the app writes data when it stops, leave it out and add a comment that tells why.
- Set `TZ=Europe/Amsterdam` if the image uses it.
- Pin the major version of an image (`nodered/node-red:5`) if the image has such tags. Watchtower updates all images each night.
- Give variables a default in the compose file (`${MQTT_PORT:-1883}`) that is the same as the default in the template.
- If a mandatory password is empty, stop with a clear `ERROR:` message. Use safe defaults (login on, sudo off).
- Bind debug or database ports to `127.0.0.1`. Publish a public port only if the protocol cannot go through Traefik.

Web services use these labels and networks:

```yaml
    labels:
      - traefik.enable=true

      #https
      - traefik.http.routers.${COMPOSE_PROJECT_NAME}-https.entrypoints=websecure
      - traefik.http.routers.${COMPOSE_PROJECT_NAME}-https.rule=${TRAEFIK_RULE}
      - traefik.http.services.${COMPOSE_PROJECT_NAME}-https.loadbalancer.server.port=1880

    networks:
      - proxynet
      - default

networks:
  proxynet:
    name: proxynet
```

- Router, service and middleware names must start with `${COMPOSE_PROJECT_NAME}`, because they are global in Traefik.
- Do not add TLS or certificate labels. The `websecure` entrypoint sets the certificate resolver and the CrowdSec middleware for all routers.
- To let the user put the Authelia login in front of a site, add `traefik.http.routers.${COMPOSE_PROJECT_NAME}-https.middlewares=${TRAEFIK_MIDDLEWARES:-}` and the template variable `TRAEFIK_MIDDLEWARES` (a `select` with off and on). Example: `nodered`. The value is `auth` or empty. A space is not empty: Traefik then disables the router (404).
  - If the router already has a middleware, put the login before it: `${TRAEFIK_MIDDLEWARES:+${TRAEFIK_MIDDLEWARES},}<other middleware>`. Example: `phpmyadmin`.
  - If the stack has more than one router for the site, add the label to each router. Example: `magento`.
  - `nextcloud` and `mosquitto` do not have this option on purpose: their client apps cannot use the Authelia login page.
- The Authelia login works only for `DOMAIN` of the core stack and its subdomains, because the session cookie is for `DOMAIN`. Other hosts get status 400.

### Networks

- `proxynet`: Traefik and all web containers. Containers of different stacks can connect to each other here.
- `dbnet`: the shared MariaDB stack and its clients. The host name is the stack name (for example `db1`).
- `default`: private to the stack. Put databases and caches only here.
- `core-internal`: the core containers. App stacks must never use it.

The Mailchannels stack has the host name `mail` (port 25, no login) on `proxynet`. Some other stacks have their own `smtp` service.

### `template.json` conventions

- Use 4 spaces for indentation. Use `"type": 3` (compose stack) and `"platform": "linux"`.
- Do not add an `id`. The build script numbers the templates in directory order. An `id` can change safely, because Portainer replaces it with the position in the list.
- `repository.url` is always `https://github.com/psy0rz/portainer-templates`.
- Each `env` item has `name`, `label`, `default` and usually `description`. Use `select` for a fixed list of values.
- Put `TRAEFIK_RULE` first for web stacks. The default is an example rule with `example.com`.
- Put `VOLUME_DRIVER` last. Copy the block from another template.
- Labels of password fields contain `(dont use $ in the password!)`.
- `note` contains important warnings. New notes are plain text, not `<h1>`.
- `COMPOSE_PROFILES` switches on optional services, for example `db` for a private database in the WordPress stacks.

## Core stack

- `core/setup.sh` makes the secrets, the Authelia users file and the CrowdSec ban page, starts the stack and configures Portainer. You can run it again. Keep it that way: it must not replace existing secrets. It is POSIX `sh`, not bash.
- These files are generated or local, and git ignores them: `.env`, `certs.yml`, `authelia/users_database.yml`, `authelia/secrets/`, `crowdsec/secrets/`, `crowdsec/ban.html`. Edit the source or the example, not these files.
- If you add a setting, add it to `core/.env-example` with a comment and its default.
- Only Traefik is on `proxynet`. This is a security boundary: a hacked app container must not reach the core containers directly. The other core containers have the label `traefik.docker.network=core-internal`.
- Admin interfaces are at `https://DOMAIN` + `ADMIN_PREFIX` (default `/server-manager`), with router priority 100000 and `middlewares=auth`. The overview page finds them automatically by their ``PathPrefix(`<ADMIN_PREFIX>/...`)`` rule. Authelia is at `/authelia`, because it does not accept a path with more than one segment.
- Router priorities: admin 100000, blocked paths 1000, normal sites the rule length, redirect of `DOMAIN` 1, maintenance page -1.
- Traefik sends its logs to VictoriaLogs only, not to stdout. CrowdSec reads the access log from there. If you switch off `accessLogs` for a router, CrowdSec does not see its requests.
- If CrowdSec stops, the sites must continue to work. Keep this behavior.
- The Authelia configuration is a Go template. Authelia also reads template syntax in comments, so do not put it there.
- The portal pages use the placeholder `{{CONTACT_EMAIL}}`. nginx replaces it, but `setup.sh` replaces it in the ban page.
- The compose service name `maintanance` is a known spelling error. Do not rename it without a request.

## Checks

There are no automated tests and there is no CI. Run these checks after a change:

```sh
./build-templates.sh
COMPOSE_PROJECT_NAME=test docker compose -f <stack>/docker-compose.yml config -q
sh -n core/setup.sh
```

- Warnings about variables that are not set are normal in the second command. The warning about `version` is normal for older stacks.
- Make sure that each `${VARIABLE}` in the compose file is in the template `env`. Exceptions: `COMPOSE_PROJECT_NAME`, and the localhost ports `HTTP_PORT`, `MYSQL_PORT` and `MARIADB_PORT`. If these ports are empty, Docker selects a free port.
- These checks do not start a container. For a new stack, also test the container itself if Docker is available.

## Style

- Write documentation, comments and template texts in English. For instructions, use ASD-STE100 (Simplified Technical English). Some old comments are in Dutch.
- Comments tell why something is necessary, not what the line does.
- Commit messages: `<stack>: <what changed>`, for example `mosquitto: add stack and template`. The body tells what the change does and why, in short sentences.
- The repository is public. Do not add real host names, customer names or passwords.

## Known problems

These problems exist now. Do not copy them. Remove an item from this list when you fix it.

- `magento/docker-compose.yml`: the source path of `fixes.ini` contains `/root/portainer-templates` two times.
- `nextcloud/docker-compose.yml`: the source and the destination of the `z_fix-restrictions.conf` mount are reversed.
- `phpmyadmin` and `mailchannels` have `VOLUME_DRIVER` in the template, but they have no volumes.
- `docs/architecture.svg` does not show the OpenSSH server, Mosquitto and Node-RED templates.

## Maintain this file

Update this file when a convention or the structure changes. Do not add information that is easy to read in the code.
