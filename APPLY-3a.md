# Step 3a - fixes and tests

Unzip over the repo root (same folder layout), then:

    npm install            # needs Node 22+ (24 LTS recommended); refreshes node_modules
    ./scripts/test.sh      # starts a disposable Postgres in Docker, runs all tests
    ./scripts/linux/k8s-build-images.sh   # builds from repo root now

Delete these old files if present (replaced by one root .dockerignore):
    services/auth-service/.dockerignore  services/core-service/.dockerignore

Behaviour changes to know about: DATE columns now come back as "YYYY-MM-DD"
strings; mileage is capped at 10,000,000; bcrypt replaced by bcryptjs (pure JS,
no native download); `POST /vehicles` through nginx no longer gets a 301.
Not tested here (no Docker/nginx in the sandbox): Docker builds, nginx, compose.
