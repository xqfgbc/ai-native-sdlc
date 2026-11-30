# consumer/

Message consumers (Kafka/SQS/events). Unpack, validate, be idempotent, call a domain service; do not access repositories directly. Message payloads live in `message/`.

The template does not add a broker dependency; add the starter and tests when integrating.
