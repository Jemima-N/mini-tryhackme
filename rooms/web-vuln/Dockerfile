FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
    apache2 php php-mysql php-curl libapache2-mod-php \
    sqlite3 php-sqlite3 \
    wget curl net-tools \
    ttyd \
    bash \
    --no-install-recommends && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

# App web vulnérable minimaliste
RUN mkdir -p /var/www/html/vuln

# Page d'accueil
COPY html/ /var/www/html/

# Script d'entrée
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 80 7700-7900

CMD ["/entrypoint.sh"]
