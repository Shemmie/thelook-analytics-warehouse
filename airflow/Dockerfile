FROM apache/airflow:3.4.1-python3.12

# The pipeline gets its own environment, because dbt and Airflow pin
# conflicting versions of the same libraries.
USER root
RUN mkdir -p /opt/pipeline && chown airflow /opt/pipeline
USER airflow

COPY --chown=airflow pyproject.toml /tmp/build/
COPY --chown=airflow python /tmp/build/python
RUN python -m venv /opt/pipeline \
    && /opt/pipeline/bin/pip install --no-cache-dir /tmp/build
