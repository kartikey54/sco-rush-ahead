# Web Gateway with this app's config baked in (no host bind mounts, so it starts the
# same way on macOS, Linux and Windows regardless of host file ownership).
FROM containers.intersystems.com/intersystems/webgateway:2026.1
USER root
COPY CSP.ini CSP.conf /webgateway-shared/
RUN chown -R www-data:www-data /webgateway-shared || true
