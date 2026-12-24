ARG BASE
FROM ${BASE}

RUN apt-get update \
  && DEBIAN_FRONTEND=noninteractive apt-get install --yes --no-install-recommends \
    dbus python3 python3-venv sudo systemd systemd-sysv \
  && rm -f /usr/sbin/policy-rc.d

COPY requirements.txt /opt/requirements.txt
RUN python3 -m venv /opt/ansible \
  && /opt/ansible/bin/pip install --quiet --requirement /opt/requirements.txt

CMD ["/sbin/init"]
