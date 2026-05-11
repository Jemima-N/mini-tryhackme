FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
    file binutils xxd strings \
    python3 python3-pip \
    wget curl \
    steghide stegseek 2>/dev/null || true \
    ttyd \
    bash zip unzip \
    --no-install-recommends && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 7700-7900

CMD ["/entrypoint.sh"]
