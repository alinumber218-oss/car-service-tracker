import { isEnabled } from './features';

describe('isEnabled', () => {
  const saved = { ...process.env };
  afterEach(() => {
    process.env = { ...saved };
  });

  it('is off when the variable is not set', () => {
    delete process.env.FEATURE_ATTACHMENTS;
    expect(isEnabled('attachments')).toBe(false);
  });

  it('is on only for the exact value "true"', () => {
    process.env.FEATURE_ATTACHMENTS = 'true';
    expect(isEnabled('attachments')).toBe(true);
    for (const v of ['false', 'TRUE', '1', 'yes', '']) {
      process.env.FEATURE_ATTACHMENTS = v;
      expect(isEnabled('attachments')).toBe(false);
    }
  });

  it('turns dashes and lower case into the variable name', () => {
    process.env.FEATURE_SERVICE_PHOTOS = 'true';
    expect(isEnabled('service-photos')).toBe(true);
    expect(isEnabled('servicePhotos')).toBe(false);
  });
});
