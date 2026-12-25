# One small image per service that runs that service's Liquibase changelogs against its database(s).
# Build from the repository root:
#   . db/liquibase/versions.env
#   docker build -f db/liquibase/Dockerfile --build-arg SERVICE=auth-service \
#     --build-arg LIQUIBASE_IMAGE --build-arg LIQUIBASE_TAG --build-arg PGJDBC_VERSION --build-arg PGJDBC_SHA256 .
# The versions come from db/liquibase/versions.env (written by scripts/liquibase/pin-versions.sh).
ARG BASE_REGISTRY=ali-devops:8081/docker-group/library
# The Liquibase image is the vendor's own (liquibase/liquibase on Docker Hub), not an official library image
ARG LIQUIBASE_IMAGE=ali-devops:8081/docker-group/liquibase/liquibase
ARG LIQUIBASE_TAG

# ---- the PostgreSQL driver: Liquibase 5 does not ship one; it is fetched through the Nexus Maven
# proxy and checked against a pinned checksum
FROM ${BASE_REGISTRY}/node:24-alpine AS driver
ARG MAVEN_URL=http://ali-devops:8081/repository/maven-central
ARG PGJDBC_VERSION
ARG PGJDBC_SHA256
RUN wget -q -O /postgresql.jar "${MAVEN_URL}/org/postgresql/postgresql/${PGJDBC_VERSION}/postgresql-${PGJDBC_VERSION}.jar" \
 && echo "${PGJDBC_SHA256}  /postgresql.jar" | sha256sum -c -

# ---- the migration image
FROM ${LIQUIBASE_IMAGE}:${LIQUIBASE_TAG}
ARG SERVICE
COPY --from=driver --chown=liquibase:liquibase /postgresql.jar /liquibase/lib/postgresql.jar
COPY --chown=liquibase:liquibase services/${SERVICE}/db/changelog /liquibase/changelog
COPY --chown=liquibase:liquibase --chmod=755 db/liquibase/run-migrations.sh /liquibase/run-migrations.sh
ENTRYPOINT ["/liquibase/run-migrations.sh"]
