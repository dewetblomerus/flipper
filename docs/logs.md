# Logs

Prod writes its logs to `~/flipper-data/logs` as JSON lines, as well as to stdout. The files rotate, and hold about 50 MB.

Each line has `time`, `level`, and `message`, and where they apply `request_id` and a failed job's `worker`, `job_id`, `args`, `attempt`, `max_attempts`, `error`, and `stacktrace`.

## Failed jobs

Each attempt of an Oban job that errors, crashes, times out, or cancels itself is logged at `error`. An error that a job returns, and a cancel, have no stacktrace.

## Reading

`GET /logs` returns `application/x-ndjson`, oldest first. It needs no login, and like the rest of Flipper answers only on the home network.

| Parameter | Keeps |
| --- | --- |
| `level=error` | that level and above |
| `since=1h` | the last minutes (`m`), hours (`h`), or days (`d`) |
| `limit=500` | the newest lines; 500 by default |

```sh
curl "$FLIPPER_URL/logs?level=error&since=1h"
```

## Secrets

The log file holds no secrets: the keys and tokens Flipper holds, and anything shaped like a credential, are written as `[FILTERED]`.
