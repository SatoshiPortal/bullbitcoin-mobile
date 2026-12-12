FROM docker.io/library/golang:1.26.4-bookworm@sha256:b305420a68d0f229d91eb3b3ed9e519fcf2cf5461da4bef997bf927e8c0bfd2b AS build

ENV GOTOOLCHAIN=local
WORKDIR /src
# The unused upstream forward-tx route targets public signet, even in Regtest.
RUN set -eu; \
    revision=e9d1f4c0407bbb14aee3e16e9ad09e900d75b60b; \
    curl --fail --silent --show-error --location \
      "https://codeload.github.com/setavenger/blindbit-oracle/tar.gz/$revision" \
      --output /tmp/blindbit.tar.gz; \
    echo 'c9a95fe9f56da0e2cfcbde940ff1228d1bcab5316e9f4e6b2ad90cca78f3e481  /tmp/blindbit.tar.gz' | sha256sum -c -; \
    tar -xf /tmp/blindbit.tar.gz --strip-components=1; \
    rm /tmp/blindbit.tar.gz; \
    route=src/server/run.go; \
    registration="$(printf '\trouter.POST("/forward-tx", api.ForwardRawTX)')"; \
    test "$(grep -Fxc "$registration" "$route")" -eq 1; \
    grep -Fxv "$registration" "$route" > "$route.tmp"; \
    mv "$route.tmp" "$route"; \
    test "$(grep -Fc '/forward-tx' "$route")" -eq 0; \
    go mod download; \
    go mod verify; \
    mkdir -p /out; \
    CGO_ENABLED=0 go build -mod=readonly -trimpath \
      -ldflags="-X main.Version=$revision" -o /out/blindbit-oracle ./src

FROM docker.io/library/busybox:1.37.0@sha256:a7dbc319b1438115a207e11930dc4bb3e643dcb3ec0bdd694bb36cd8fad289ec
COPY --from=build /out/blindbit-oracle /usr/local/bin/blindbit-oracle
ENTRYPOINT ["/usr/local/bin/blindbit-oracle"]
