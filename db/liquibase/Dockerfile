# One small image per service that runs that service's Liquibase changelogs against its database(s).
# The image build needs no network access: the PostgreSQL driver is downloaded and checksum-checked
# BEFORE the build by scripts/liquibase/fetch-driver.sh (db/liquibase/driver/postgresql.jar).
# Build from the repository root:
#   . db/liquibase/versions.env && sh scripts/liquibase/fetch-driver.sh
#   docker build -f db/liquibase/Dockerfile --build-arg SERVICE=auth-service \
#     --build-arg LIQUIBASE_IMAGE --build-arg LIQUIBASE_TAG .
# The versions come from db/liquibase/versions.env (written by scripts/liquibase/pin-versions.sh).

# The Liquibase image is the vendor's own (liquibase/liquibase on Docker Hub), not an official library image.
# Liquibase 5 ships no database drivers, hence the COPY of the driver below.
ARG LIQUIBASE_IMAGE=ali-devops:8081/docker-group/liquibase/liquibase
ARG LIQUIBASE_TAG
FROM ${LIQUIBASE_IMAGE}:${LIQUIBASE_TAG}
ARG SERVICE
# lpm (Liquibase Package Manager) installs extensions; migrations never use it, and its Go runtime carries
# four HIGH CVEs. Removing it is cleaner than ignoring them.
USER root
RUN rm -f /liquibase/bin/lpm
USER liquibase
COPY --chown=liquibase:liquibase db/liquibase/driver/postgresql.jar /liquibase/lib/postgresql.jar
COPY --chown=liquibase:liquibase services/${SERVICE}/db/changelog /liquibase/changelog
COPY --chown=liquibase:liquibase --chmod=755 db/liquibase/run-migrations.sh /liquibase/run-migrations.sh
ENTRYPOINT ["/liquibase/run-migrations.sh"]
