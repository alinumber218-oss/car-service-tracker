import { errorMessage } from '../src/utils/errorMessage';

const apiError = (error: unknown, status = 400) => ({ response: { status, data: { error } } });

describe('errorMessage', () => {
  it('returns the text of a plain error', () => {
    expect(errorMessage(apiError('Invalid email or password', 401))).toBe('Invalid email or password');
  });

  it('turns zod field errors into text instead of an object', () => {
    const err = apiError({ formErrors: [], fieldErrors: { password: ['Password must be at least 8 characters'], email: ['Invalid email'] } });
    const text = errorMessage(err);
    expect(typeof text).toBe('string');
    expect(text).toBe('password: Password must be at least 8 characters; email: Invalid email');
  });

  it('includes form-level errors', () => {
    expect(errorMessage(apiError({ formErrors: ['Bad request'], fieldErrors: {} }))).toBe('Bad request');
  });

  it('describes a timeout and a missing network', () => {
    expect(errorMessage({ code: 'ECONNABORTED', message: 'timeout of 10000ms exceeded' })).toMatch(/did not answer/);
    expect(errorMessage({ message: 'Network Error', request: {} })).toMatch(/Cannot reach the server/);
  });

  it('does not show server internals for a 500', () => {
    expect(errorMessage({ response: { status: 500, data: { error: { stack: 'x' } } } })).toMatch(/server had a problem/);
  });

  it('falls back for anything else, including non-errors', () => {
    expect(errorMessage(undefined, 'fallback')).toBe('fallback');
    expect(errorMessage(null)).toMatch(/Something went wrong/);
    expect(errorMessage(apiError({ unexpected: 1 }), 'fallback')).toBe('fallback');
    expect(errorMessage({ response: { data: { error: 42 } } }, 'fallback')).toBe('fallback');
  });

  it('cuts very long text', () => {
    expect(errorMessage(apiError('x'.repeat(1000))).length).toBeLessThanOrEqual(300);
  });
});
