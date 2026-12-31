import { isoDate, parseUuid } from './validation';

describe('parseUuid', () => {
  it('accepts a UUID', () => {
    expect(parseUuid('3f2b8c1e-5d4a-4b7e-9c1d-2a6f8e0b1c3d')).toBe('3f2b8c1e-5d4a-4b7e-9c1d-2a6f8e0b1c3d');
  });
  it.each(['abc', '', undefined, 42, ['x']])('rejects %p', (value) => {
    expect(parseUuid(value)).toBeNull();
  });
});

describe('isoDate', () => {
  it('accepts a real date', () => {
    expect(isoDate.safeParse('2026-02-28').success).toBe(true);
    expect(isoDate.safeParse('2028-02-29').success).toBe(true); // leap year
  });
  it.each(['2026-02-31', '2026-13-01', '2026-5-1', '05/01/2026', '2026-05-01T10:00:00Z', ''])(
    'rejects %p',
    (value) => {
      expect(isoDate.safeParse(value).success).toBe(false);
    },
  );
});
