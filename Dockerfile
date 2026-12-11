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
