FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
    samba ldap-utils \
    python3 python3-pip \
    nmap netcat-openbsd \
    ttyd \
    bash curl wget \
    --no-install-recommends && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 139 445 389 7700-7900

CMD ["/entrypoint.sh"]
