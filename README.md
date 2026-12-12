# file-jobq

A small file-backed job queue for shell scripts. Jobs move through
`queue`, `claimed`, `done`, and `failed` directories under a single
home directory. Claims are atomic moves, so multiple workers can poll
the same queue without a broker.

## Quick start

```sh
bin/jobq init
id=$(bin/jobq enqueue dns.sync 'zone=example.org')
bin/jobq claim worker-a
bin/jobq done "$id"
```

The default home is `.jobq` in the current directory. Use `-C` or
`JOBQ_HOME` to point elsewhere.

## Commands and flags

| Flag or command | Meaning |
| --- | --- |
| `-C DIR`, `--home DIR` | Queue home directory. Defaults to `.jobq`. |
| `JOBQ_HOME` | Environment default for the queue home. |
| `init` | Create `queue`, `claimed`, `done`, and `failed`. |
| `enqueue NAME [PAYLOAD]` | Write a pending job and print its id. |
| `claim [WORKER]` | Atomically move the oldest pending job to claimed. |
| `done ID` | Move a claimed job to done. |
| `fail ID` | Move a claimed job to failed. |
| `list [STATE]` | List ids and names for a state. |

Names may contain letters, digits, dots, underscores, and hyphens.
Payloads are stored on one line; embedded newlines are rejected.
Ids look like `j-EPOCH-RANDOM` and are not reused.

## Sample session

```sh
$ bin/jobq init
$ bin/jobq enqueue dns.sync 'zone=example.org'
j-1710000000-1234
$ bin/jobq claim worker-a
j-1710000000-1234
$ bin/jobq list claimed
j-1710000000-1234 dns.sync
$ bin/jobq done j-1710000000-1234
$ bin/jobq list done
j-1710000000-1234 dns.sync
```

Exit codes: `0` success, `1` no job or missing state, `2` usage error.

## Tests

```sh
tests/run.sh
```

The test script uses a temporary queue home and checks enqueue, claim,
done, fail, listing, invalid ids, and one-line payload validation. No
network access or package installs are required.
