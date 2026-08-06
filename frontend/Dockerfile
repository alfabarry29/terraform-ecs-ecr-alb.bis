FROM httpd:2.4.63-alpine

COPY index.html /usr/local/apache2/htdocs/
COPY assets/ /usr/local/apache2/htdocs/assets/

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
  CMD wget -q --spider http://localhost/ || exit 1