import amqplib, { Channel, ChannelModel } from 'amqplib';
import type { ServiceLogCreatedEvent } from '@car-tracker/shared-types';

const EXCHANGE = process.env.SERVICE_LOG_EVENTS_EXCHANGE || 'service-log-events';

/** After a failed connection attempt, wait this long before trying again. */
const RETRY_AFTER_MS = 5000;

let connection: ChannelModel | null = null;
let channel: Channel | null = null;
let connecting: Promise<Channel | null> | null = null;
let lastFailureAt = 0;

async function connect(): Promise<Channel | null> {
  let conn: ChannelModel | undefined;
  try {
    conn = await amqplib.connect(process.env.RABBITMQ_URL || 'amqp://guest:guest@localhost:5672');

    // An EventEmitter with no 'error' listener throws, which would crash the
    // service whenever the broker drops the connection. Always listen.
    conn.on('error', (err: unknown) => {
      // eslint-disable-next-line no-console
      console.error('RabbitMQ connection error:', err);
    });
    conn.on('close', () => {
      if (connection === conn) {
        connection = null;
        channel = null; // the next publish reconnects
      }
    });

    const ch = await conn.createChannel();
    ch.on('error', (err: unknown) => {
      // eslint-disable-next-line no-console
      console.error('RabbitMQ channel error:', err);
    });
    ch.on('close', () => {
      if (channel === ch) channel = null;
    });
    await ch.assertExchange(EXCHANGE, 'fanout', { durable: true });

    connection = conn;
    channel = ch;
    return ch;
  } catch (err) {
    lastFailureAt = Date.now();
    // eslint-disable-next-line no-console
    console.error('Could not connect to RabbitMQ, event not published:', err);
    // Do not leak a half-open connection.
    await conn?.close().catch(() => undefined);
    return null;
  }
}

async function getChannel(): Promise<Channel | null> {
  if (channel) return channel;
  if (Date.now() - lastFailureAt < RETRY_AFTER_MS) return null;
  if (!connecting) {
    connecting = connect().finally(() => {
      connecting = null;
    });
  }
  return connecting;
}

/**
 * Publishes an event. Best-effort by design: this never throws, so a broker
 * problem can never fail the request that saved the service log.
 */
export async function publishServiceLogCreated(event: ServiceLogCreatedEvent): Promise<void> {
  try {
    const ch = await getChannel();
    if (!ch) return;
    ch.publish(EXCHANGE, '', Buffer.from(JSON.stringify(event)), {
      contentType: 'application/json',
      persistent: true,
    });
  } catch (err) {
    channel = null; // the channel may be dead; reconnect on the next publish
    // eslint-disable-next-line no-console
    console.error('Could not publish service_log.created event:', err);
  }
}
