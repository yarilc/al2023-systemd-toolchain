# Amazon Linux 2023.12.20261120
FROM public.ecr.aws/amazonlinux/amazonlinux@sha256:5c38fd85b00ce8c094315d9b71f671f880052314a22bd25f1a027821bf61d9d7

RUN --mount=type=secret,id=build-ca,required=true \
    set -eu; \
    test "$(rpm -q --qf '%{VERSION}' system-release)" = 2023.12.20261120; \
    SSL_CERT_FILE=/run/secrets/build-ca CURL_CA_BUNDLE=/run/secrets/build-ca \
        dnf -y --setopt=sslcacert=/run/secrets/build-ca --releasever=2023.12.20261120 install systemd; \
    test -x /sbin/init; \
    dnf clean all

STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
