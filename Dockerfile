FROM alpine:3.23 AS build-stage

ARG TINYPROXY_COMMIT
ARG USER_ID=1000
RUN set -eu; \
    case "${TINYPROXY_COMMIT:-}" in \
        ''|*[!0-9a-f]*) echo >&2 "TINYPROXY_COMMIT must be a full lowercase Git SHA"; exit 1 ;; \
    esac; \
    if [ "${#TINYPROXY_COMMIT}" -ne 40 ]; then \
        echo >&2 "TINYPROXY_COMMIT must be 40 hexadecimal characters"; \
        exit 1; \
    fi; \
    case "$USER_ID" in \
        ''|0*|*[!0-9]*) echo >&2 "USER_ID must be a positive numeric UID"; exit 1 ;; \
    esac; \
    if ! [ "$USER_ID" -le 2147483647 ] 2>/dev/null; then \
        echo >&2 "USER_ID exceeds the supported UID range"; \
        exit 1; \
    fi

RUN apk add --no-cache autoconf automake binutils build-base ca-certificates git \
    && adduser -D -s /sbin/nologin builder \
    && install -d -o builder -g builder /home/builder/tinyproxy
USER builder
WORKDIR /home/builder/tinyproxy

RUN set -eu; \
    git init --quiet; \
    git fetch --no-tags --depth=1 https://github.com/tinyproxy/tinyproxy.git "$TINYPROXY_COMMIT"; \
    git checkout --quiet --detach FETCH_HEAD; \
    test "$(git rev-parse HEAD)" = "$TINYPROXY_COMMIT"

RUN set -eu; \
    LDFLAGS=-static ./autogen.sh \
        --enable-filter \
        --disable-xtinyproxy \
        --disable-upstream \
        --disable-reverse \
        --disable-transparent \
        --disable-manpage-support; \
    make -j"$(nproc)"; \
    readelf -W -l -d src/tinyproxy > elf-headers; \
    if grep -Eq '[[:space:]]INTERP[[:space:]]|\(NEEDED\)' elf-headers; then \
        echo >&2 "Tinyproxy must be statically linked"; \
        exit 1; \
    fi

FROM scratch AS run-stage

COPY --from=build-stage --chown=0:0 --chmod=0555 /home/builder/tinyproxy/src/tinyproxy /tinyproxy
COPY --from=build-stage --chown=0:0 --chmod=0444 /home/builder/tinyproxy/data/templates/default.html /default.html

ARG USER_ID=1000
USER ${USER_ID}:${USER_ID}
EXPOSE 8888/tcp
CMD ["/tinyproxy", "-d", "-c", "/tinyproxy.conf"]
