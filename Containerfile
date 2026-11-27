# Amazon Linux 2023.12.20261120
FROM public.ecr.aws/amazonlinux/amazonlinux@sha256:5c38fd85b00ce8c094315d9b71f671f880052314a22bd25f1a027821bf61d9d7

RUN test "$(rpm -q --qf '%{VERSION}' system-release)" = 2023.12.20261120 \
    && dnf -y --releasever=2023.12.20261120 install systemd \
    && test -x /sbin/init \
    && dnf clean all

STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
