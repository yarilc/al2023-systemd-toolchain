# Amazon Linux 2023.12.20261210
FROM public.ecr.aws/amazonlinux/amazonlinux@sha256:1c4790c50f55b2e7b1640de5c0f064f76065d52f81182763b54f968853fc34a3

RUN --mount=type=secret,id=build-ca,required=true \
    set -eu; \
    test "$(rpm -q --qf '%{VERSION}' system-release)" = 2023.12.20261210; \
    SSL_CERT_FILE=/run/secrets/build-ca CURL_CA_BUNDLE=/run/secrets/build-ca \
        dnf -y --setopt=sslcacert=/run/secrets/build-ca --releasever=2023.12.20261210 install systemd; \
    test -x /sbin/init; \
    dnf clean all

STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
