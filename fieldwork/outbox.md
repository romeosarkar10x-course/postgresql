# How many times did the shipment arrive?

A harbour order adds three units to stock. A publisher sends the event to a queue, then disappears before recording
success. A consumer also disappears after updating stock. Predict how many deliveries and credits a retry can produce.

Use the [Node service setup](service.md) with Linux amd64, Node 26, dependencies and both images cached. Run only
trusted SQL. The [driver](outbox.cjs) uses separate Node processes and a private PostgreSQL socket inside a disposable
container.

## Receive one event

Write `receive(int,int) RETURNS void`. The arguments are a stable order event ID and positive units. The caller
validates units and guarantees immutable payloads. Record the first delivery in
`receipts(event int PRIMARY KEY, units int NOT NULL)` and add its units to the one row in `stock(units int NOT NULL)`.
Further deliveries of that event must leave both tables unchanged. Keep both writes in the caller's transaction. Try
your solution before opening the example.

<details>
<summary>One solution</summary>

```sh
cat > harbour-outbox.sql << 'SQL'
CREATE FUNCTION receive(int,int) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO receipts VALUES ($1,$2) ON CONFLICT (event) DO NOTHING;
    IF FOUND THEN UPDATE stock SET units=units+$2; END IF;
END
$$;
SQL
./fieldwork/run.sh outbox 17.12 harbour harbour-outbox.sql
./fieldwork/run.sh outbox 18.7 harbour harbour-outbox.sql
```

</details>

## Reconstruct the deliveries

1. Follow the rolled-back order batch and the committed batch. Each order and its publish job share a transaction. The
   queue is another set of PostgreSQL rows. Enqueue and acknowledgement commit separately to model a delivery gap.
2. While one claim holds a row lock, predict the rival's choice under FOR UPDATE SKIP LOCKED. The rival skips the only
   matching publisher row. Later it claims a different delivery of the same event. Compare job ID with event ID.
3. Each committed claim starts a one-minute lease and increments the attempt number. The harness moves a deadline into
   the past to force expiry. An expired owner cannot acknowledge even before reassignment. After reassignment the old
   attempt number also fails. The worker locks and checks ownership again before writing. Explain why the stale consumer
   of event 3 cannot add five units.
4. On event 1 the publisher dies by SIGKILL once before enqueue commits and once after commit but before
   acknowledgement. Count zero, then one, then two durable deliveries after the successful retry. The first consumer
   dies at the same boundaries around receipt and stock. Expect zero, then three units. Both its retry and the rival
   must leave three. A separate external service would need to honor an idempotency key itself. Keep receipts through
   the replay window.
5. Event 2 carries −1 units. After two validation failures it stays dead for investigation. Event 3 still progresses.
   Before [restart](outbox.sh), predict the seven job states, attempt counts, two receipts and eight units in stock.
   Recovery checks all rows and cleared deadlines. Explain why dropping the poison job would hide an unresolved order.

## Independent replay

Close the guide and write `depot.sql`. Run `./fieldwork/run.sh outbox 18.7 depot depot.sql` and repeat on 17.12. Event 1
now carries eight units. Record a timeline of attempts, acknowledgements, receipts and balances. Explain why a unique
delivery ID alone cannot prevent duplicate credits. Compare the [alternative and negative checks](../tests/outbox.sh).
