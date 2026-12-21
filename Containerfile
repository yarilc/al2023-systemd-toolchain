# Amazon Linux 2023.12.20261219
FROM public.ecr.aws/amazonlinux/amazonlinux@sha256:9e9af0f7601231ecd771b27e649d6a6e857f3b527d269950c648cc5eaf4cfa1f

RUN --mount=type=secret,id=build-ca,required=true \
    set -eu; \
    test "$(rpm -q --qf '%{VERSION}' system-release)" = 2023.12.20261219; \
    SSL_CERT_FILE=/run/secrets/build-ca CURL_CA_BUNDLE=/run/secrets/build-ca \
        dnf -y --setopt=sslcacert=/run/secrets/build-ca --releasever=2023.12.20261219 install systemd; \
    test -x /sbin/init; \
    dnf clean all

STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
