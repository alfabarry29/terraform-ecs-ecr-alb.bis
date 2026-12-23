FROM httpd:2.4.72-alpine@sha256:5f1037c652aeef1cba075073b478cccb3427c3926acf939f838f3eba33425b34

RUN apk --no-cache add busybox=1.38.0-r13 busybox-binsh=1.38.0-r13 ssl_client=1.38.0-r13

COPY index.html /usr/local/apache2/htdocs/
COPY assets/ /usr/local/apache2/htdocs/assets/

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
  CMD wget -q --spider http://localhost/ || exit 1