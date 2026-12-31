import { EventEmitter } from 'events';

const mockConnect = jest.fn();
jest.mock('amqplib', () => ({ __esModule: true, default: { connect: (...args: unknown[]) => mockConnect(...args) } }));

class FakeChannel extends EventEmitter {
  assertExchange = jest.fn().mockResolvedValue({});
  publish = jest.fn().mockReturnValue(true);
}

class FakeConnection extends EventEmitter {
  channel = new FakeChannel();
  createChannel = jest.fn().mockResolvedValue(this.channel);
  close = jest.fn().mockResolvedValue(undefined);
}

const event = {
  eventType: 'service_log.created' as const,
  vehicleId: 'v1',
  serviceTypeId: 1,
  serviceDate: '2026-05-01',
  mileageAtService: 1000,
};

/** Fresh module state for each test (the publisher keeps its connection in module variables). */
function loadPublisher(): typeof import('./publisher') {
  let mod!: typeof import('./publisher');
  jest.isolateModules(() => {
    mod = require('./publisher');
  });
  return mod;
}

let now = 1_000_000;

beforeEach(() => {
  mockConnect.mockReset();
  now = 1_000_000;
  jest.spyOn(Date, 'now').mockImplementation(() => now);
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
});

afterEach(() => jest.restoreAllMocks());

describe('publishServiceLogCreated', () => {
  it('publishes the event as persistent JSON to the exchange', async () => {
    const conn = new FakeConnection();
    mockConnect.mockResolvedValue(conn);
    const { publishServiceLogCreated } = loadPublisher();

    await publishServiceLogCreated(event);

    expect(conn.channel.assertExchange).toHaveBeenCalledWith('service-log-events', 'fanout', { durable: true });
    const [exchange, routingKey, body, options] = conn.channel.publish.mock.calls[0];
    expect(exchange).toBe('service-log-events');
    expect(routingKey).toBe('');
    expect(JSON.parse(body.toString())).toEqual(event);
    expect(options).toEqual({ contentType: 'application/json', persistent: true });
  });

  it('does not throw when the broker is down', async () => {
    mockConnect.mockRejectedValue(new Error('ECONNREFUSED'));
    const { publishServiceLogCreated } = loadPublisher();

    await expect(publishServiceLogCreated(event)).resolves.toBeUndefined();
  });

  it('does not hammer a broker that just failed, and retries later', async () => {
    mockConnect.mockRejectedValueOnce(new Error('ECONNREFUSED'));
    const { publishServiceLogCreated } = loadPublisher();

    await publishServiceLogCreated(event);
    await publishServiceLogCreated(event); // too soon: no new attempt
    expect(mockConnect).toHaveBeenCalledTimes(1);

    now += 6000; // past the retry delay
    const conn = new FakeConnection();
    mockConnect.mockResolvedValue(conn);
    await publishServiceLogCreated(event);
    expect(mockConnect).toHaveBeenCalledTimes(2);
    expect(conn.channel.publish).toHaveBeenCalledTimes(1);
  });

  it('closes a half-open connection when setting up the channel fails', async () => {
    const conn = new FakeConnection();
    conn.createChannel.mockRejectedValue(new Error('channel refused'));
    mockConnect.mockResolvedValue(conn);
    const { publishServiceLogCreated } = loadPublisher();

    await publishServiceLogCreated(event);

    expect(conn.close).toHaveBeenCalled();
  });

  it('survives a connection error event instead of crashing the process', async () => {
    const conn = new FakeConnection();
    mockConnect.mockResolvedValue(conn);
    const { publishServiceLogCreated } = loadPublisher();
    await publishServiceLogCreated(event);

    // An EventEmitter with no 'error' listener would throw here.
    expect(() => conn.emit('error', new Error('socket hang up'))).not.toThrow();
  });

  it('reconnects on the next publish after the connection closes', async () => {
    const first = new FakeConnection();
    const second = new FakeConnection();
    mockConnect.mockResolvedValueOnce(first).mockResolvedValueOnce(second);
    const { publishServiceLogCreated } = loadPublisher();

    await publishServiceLogCreated(event);
    first.emit('close');
    await publishServiceLogCreated(event);

    expect(mockConnect).toHaveBeenCalledTimes(2);
    expect(second.channel.publish).toHaveBeenCalledTimes(1);
  });

  it('swallows an error thrown while publishing and reconnects next time', async () => {
    const first = new FakeConnection();
    first.channel.publish.mockImplementation(() => {
      throw new Error('channel closed');
    });
    const second = new FakeConnection();
    mockConnect.mockResolvedValueOnce(first).mockResolvedValueOnce(second);
    const { publishServiceLogCreated } = loadPublisher();

    await expect(publishServiceLogCreated(event)).resolves.toBeUndefined();
    await publishServiceLogCreated(event);

    expect(second.channel.publish).toHaveBeenCalledTimes(1);
  });

  it('shares one connection attempt between simultaneous publishes', async () => {
    const conn = new FakeConnection();
    mockConnect.mockResolvedValue(conn);
    const { publishServiceLogCreated } = loadPublisher();

    await Promise.all([publishServiceLogCreated(event), publishServiceLogCreated(event), publishServiceLogCreated(event)]);

    expect(mockConnect).toHaveBeenCalledTimes(1);
    expect(conn.channel.publish).toHaveBeenCalledTimes(3);
  });
});
