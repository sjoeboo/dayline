# Dayline Server (docs/SELF_HOSTING.md). Build from the repository root:
#   docker build -f Server/Dockerfile -t dayline-server .
# `--target test` runs the server's tests on Linux instead.

FROM swift:6.4-noble AS build
RUN apt-get update && apt-get install -y --no-install-recommends libsqlite3-dev && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY Packages/DaylineKit Packages/DaylineKit
COPY Server/Package.swift Server/Package.resolved Server/
RUN cd Server && swift package resolve
COPY Server/Sources Server/Sources
COPY Server/Tests Server/Tests
RUN cd Server && swift build -c release --static-swift-stdlib --product dayline-server \
    && cp "$(swift build -c release --show-bin-path)/dayline-server" /dayline-server

FROM build AS test
RUN cd Server && swift test

FROM ubuntu:noble
RUN apt-get update && apt-get install -y --no-install-recommends libsqlite3-0 ca-certificates tzdata \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --home-dir /data dayline && mkdir -p /data && chown dayline /data
COPY --from=build /dayline-server /usr/local/bin/dayline-server
USER dayline
ENV DAYLINE_DATA_DIR=/data DAYLINE_PORT=8080
VOLUME /data
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/dayline-server"]
