# Step 2a: Nexus repositories

Creates the repositories the project needs in your Nexus and checks that they
download real files. It does not change `.npmrc`, Gradle files, Dockerfiles or
the cluster; that is step 2b.

Needs Python 3 on the Mac. The script has been tested only against a
stand-in server, not a real Nexus.

## 1. Publish the Docker ports
The Docker repositories use ports **8082** (pull) and **8083** (push). Nexus runs
in Docker, so the container must publish them. See what it publishes now:

    docker ps --format '{{.Names}}  {{.Ports}}'
    docker inspect <nexus-container-name> --format '{{json .Mounts}}'

If 8082 and 8083 are missing, the container has to be recreated with them. This
is safe only if `/nexus-data` is on a volume or a folder on the VM (the second
command shows it). If it is not, stop and ask before going further.
With Docker Compose, the service looks like this (keep your own image tag and volume):

    ports:
      - "8081:8081"
      - "8082:8082"
      - "8083:8083"

Recreate with `docker compose up -d`. Do not run `docker compose down -v`: the `-v`
deletes the data. If the VM has a firewall: `sudo ufw allow 8082:8083/tcp`.
Nexus takes a few minutes to start again.

## 2. Create the repositories
The user is `admin`. If you never changed its password, the first-run password is
in the container: `docker exec <nexus-container-name> cat /nexus-data/admin.password`
(the file disappears once you change the password in the web page).

    python3 scripts/nexus/bootstrap.py setup           # preview
    python3 scripts/nexus/bootstrap.py setup --apply

To use another address or user: `--url http://IP:8081`, `--user NAME`.
The script sends the password over plain HTTP. Do this only on your own network.
If a repository fails, the script prints Nexus's message, carries on and exits with
an error. Send me that message.

## 3. Check
    python3 scripts/nexus/bootstrap.py check

It downloads one file through each group. The first download of each file is
slow, because Nexus fetches it from the internet. Run it again if one check fails.

## 4. Try Docker
Docker Desktop, then Settings, then Docker Engine: add the two ports and restart.

    "insecure-registries": ["ali-devops:8082", "ali-devops:8083"]

Then:

    docker login ali-devops:8082
    docker pull ali-devops:8082/library/alpine:3.20

If the pull works, open the Nexus web page, then Browse, and check that
`docker-hub-proxy` now holds the image.

## What the script does not do
- It never changes or deletes a repository that already exists.
- It adds the DockerToken and NpmToken realms so logins work. It does not turn on
  anonymous access. Your decision: with it on, anyone on your network can read
  everything; with it off, every pull needs a login.
- It does not create CocoaPods, Alpine, apt or RubyGems repositories, or users (step 2b).

## Limits
Community Edition: 40,000 components or 100,000 requests per day; above either,
new components cannot be added. Watch the Usage Center on the Nexus home page.
