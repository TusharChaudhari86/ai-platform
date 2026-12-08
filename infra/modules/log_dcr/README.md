# Module: log_dcr

A Direct data collection rule for the AI platform's log tables (logging plan L3). log-ingest posts rows for each table to the rule's own `logs_ingestion_endpoint` with the Logs Ingestion API; the rule writes them unchanged (`source` transform) into the custom tables the `log_tables` module created. No Data Collection Endpoint is needed.

## What it guarantees

- One input stream per table, declared from the `log_schema` module, so streams and tables have the same columns. A column a stream does not declare is dropped without an error.
- Only callers with `Monitoring Metrics Publisher` on the rule can post (granted by the `aks` stack to log-ingest's identity).

Used by: `env/data`.

## Test

```bash
# from infra/
scripts/check.sh test modules/log_dcr
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
