# Rush Ahead on InterSystems Supply Chain Orchestrator Community Edition
ARG IMAGE=containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
FROM $IMAGE

WORKDIR /home/irisowner/rushahead
COPY --chown=irisowner:irisowner . .

# Start IRIS once at build time: install IPM, then install this module with IPM
# (downloads and loads the contest data, loads the Rush Ahead dataset, runs the first
# simulation, builds cubes, raises issues, registers KPIs) and run the unit tests.
RUN iris start IRIS \
 && iris session IRIS < iris.script \
 && iris stop IRIS quietly

# Online demo (InterSystems Developer Cloud runs this one image on port 52773): the IRIS
# web server serves only /rushahead/, and DEMO_MODE=1 replaces the default passwords. See demo/.
USER root
RUN cp /home/irisowner/rushahead/demo/httpd-local.conf /usr/irissys/httpd/conf/httpd-local.conf \
 && chown irisowner:irisowner /usr/irissys/httpd/conf/httpd-local.conf \
 && chmod +x /home/irisowner/rushahead/demo/start.sh /home/irisowner/rushahead/demo/after-start.sh
USER irisowner
ENTRYPOINT ["/tini", "--", "/home/irisowner/rushahead/demo/start.sh"]
